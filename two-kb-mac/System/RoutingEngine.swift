import AppKit
@preconcurrency import CoreFoundation
import CoreGraphics
import os

/// Runs the event tap on its own thread and carries out what the Router decides.
/// Nothing here records or logs which keys are pressed.
nonisolated final class RoutingEngine: @unchecked Sendable {
    // All called on the main thread.
    var onCatalogue: (@MainActor (KeyboardCatalogue) -> Void)?
    var onKeyboardUsed: (@MainActor (KeyboardID) -> Void)?
    var onProblem: (@MainActor (Problem) -> Void)?
    var onSwitched: (@MainActor (KeyboardID) -> Void)?

    private static let marker: Int64 = 0x324B42
    private static let idBits: Int64 = 40
    private static let log = Logger(subsystem: "com.abdallahkamash.twokeyboards", category: "switching")

    private let monitor = KeyboardMonitor()
    private let switcher = FocusSwitcher()

    // Set on the main thread before the engine's thread starts.
    private var tap: CFMachPort?
    private var runLoop: CFRunLoop?

    // Used only on the engine's thread.
    private var router = Router(environment: RouterEnvironment())
    private var shortcuts = SystemShortcuts(system: [])
    private var held: [UInt64: CGEvent] = [:]
    private var pressedKeys = HeldKeys()
    private var lastID: UInt64 = 0
    private var deadlineTimer: CFRunLoopTimer?
    private var lastKeyboard: KeyboardID?
    private var reportsEveryKey = false
    private var switchStarted = 0
    #if DEBUG
    private var counts: [String: Int] = [:]
    private var lastCountLog = 0
    #endif

    // MARK: Control, from the main thread

    /// Returns false if macOS refuses the event tap, which means a permission is missing.
    @MainActor func start() -> Bool {
        guard tap == nil else { return true }
        let types: [CGEventType] = [.keyDown, .keyUp, .flagsChanged]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, event, context in
                Unmanaged<RoutingEngine>.fromOpaque(context!).takeUnretainedValue().received(type, event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        self.tap = tap

        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [self] in
            runLoop = CFRunLoopGetCurrent()
            setUpThread(tap)
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "routing-engine"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        return true
    }

    @MainActor func stop() {
        guard let tap, let runLoop else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        switcher.cancel()
        perform { [self] in
            held = [:]
            pressedKeys = HeldKeys()
            router = Router(environment: RouterEnvironment())
            monitor.stop(on: runLoop)
            CFMachPortInvalidate(tap)
            CFRunLoopStop(runLoop)
        }
        self.tap = nil
        self.runLoop = nil
    }

    @MainActor func update(_ environment: RouterEnvironment) {
        perform { [self] in
            if !environment.isActive { switcher.cancel() }
            apply(router.update(environment, now: Self.now))
        }
    }

    @MainActor func update(_ shortcuts: SystemShortcuts) {
        perform { [self] in self.shortcuts = shortcuts }
    }

    @MainActor func resume(_ keyboard: KeyboardID) {
        perform { [self] in router.resume(keyboard) }
    }

    /// macOS can turn a tap off, for example across sleep.
    @MainActor func ensureEnabled() {
        guard let tap, !CGEvent.tapIsEnabled(tap: tap) else { return }
        // Done on the engine's thread. If that thread is stuck, the tap must stay off, or every
        // key would wait for it.
        perform { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    /// While setting up, every press identifies its keyboard, not only a change of keyboard.
    @MainActor func setReportsEveryKey(_ isOn: Bool) {
        perform { [self] in reportsEveryKey = isOn }
    }

    // MARK: The engine's thread

    private func setUpThread(_ tap: CFMachPort) {
        let loop = CFRunLoopGetCurrent()
        CFRunLoopAddSource(loop, CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        let timer = CFRunLoopTimerCreateWithHandler(nil, .greatestFiniteMagnitude, 1e9, 0, 0) { [weak self] _ in
            guard let self else { return }
            apply(router.tick(now: Self.now))
        }
        CFRunLoopAddTimer(loop, timer, .commonModes)
        deadlineTimer = timer
        let refresh = CFRunLoopTimerCreateWithHandler(nil, CFAbsoluteTimeGetCurrent() + 3, 3, 0, 0) { [weak self] _ in
            self?.monitor.refresh()
        }
        CFRunLoopAddTimer(loop, refresh, .commonModes)

        monitor.onChange = { [weak self] catalogue in self?.notify { $0.onCatalogue?(catalogue) } }
        monitor.onLateSource = { [weak self] id, source in
            guard let self else { return }
            noteUse(of: source)
            pressedKeys.identified(id: id, as: source)
            apply(router.identified(id, as: source, now: Self.now))
        }
        if let loop { monitor.start(on: loop) }
        let catalogue = monitor.catalogue
        notify { $0.onCatalogue?(catalogue) }
    }

    private func received(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return pass
        }
        let mark = event.getIntegerValueField(.eventSourceUserData)
        if mark >> Self.idBits == Self.marker {
            apply(router.replayObserved(UInt64(mark & ((1 << Self.idBits) - 1)), now: Self.now))
            return pass
        }

        lastID += 1
        let code = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
        let key = describe(type, event, code: code, id: lastID)
        switch key.kind {
        case .down:
            noteUse(of: key.source)
            pressedKeys.pressed(code: code, id: key.id, source: key.source)
        case .repeat:
            if pressedKeys.isDropped(code: code) { return nil }
        case .up:
            pressedKeys.released(code: code)
        case .modifiers:
            break
        }
        let (decision, effects) = router.key(key, now: Self.now)
        if decision == .hold { held[key.id] = event.copy() }
        #if DEBUG
        if key.kind == .down { count(key.source, decision) }
        #endif
        apply(effects)
        return decision == .pass ? pass : nil
    }

    private func describe(_ type: CGEventType, _ event: CGEvent, code: UInt16, id: UInt64) -> Key {
        let kind: Key.Kind = switch type {
        case .keyUp: .up
        case .flagsChanged: .modifiers
        default: event.getIntegerValueField(.keyboardEventAutorepeat) == 0 ? .down : .repeat
        }
        guard kind == .down || kind == .repeat else {
            return Key(id: id, kind: kind, source: .unknown, isSystemShortcut: false)
        }
        var source = monitor.source(of: event, keyID: id, isKeyDown: kind == .down)
        if source == .unknown, kind == .repeat { source = pressedKeys.source(code: code) }
        return Key(
            id: id, kind: kind, source: source,
            isSystemShortcut: shortcuts.contains(Shortcut(keyCode: code, modifiers: event.flags.rawValue))
        )
    }

    private func apply(_ effects: [Effect]) {
        for effect in effects {
            switch effect {
            case .focus(let window):
                switchStarted = Self.now
                switcher.focus(window) { [weak self] result in self?.perform { $0.finished(result) } }
            case .checkOverlay:
                switcher.checkOverlay { [weak self] isActive in
                    self?.perform { $0.apply($0.router.overlayResult(isActive: isActive, now: Self.now)) }
                }
            case .replay(let ids): ids.forEach(replay)
            case .discard(let ids):
                for id in ids {
                    held[id] = nil
                    pressedKeys.dropped(id: id)
                }
            case .beep: DispatchQueue.main.async { NSSound.beep() }
            case .problem(let problem): notify { $0.onProblem?(problem) }
            }
        }
        let next = router.nextDeadline.map { CFAbsoluteTimeGetCurrent() + Double(max(0, $0 - Self.now)) / 1000 }
        if let deadlineTimer { CFRunLoopTimerSetNextFireDate(deadlineTimer, next ?? .greatestFiniteMagnitude) }
    }

    private func finished(_ result: FocusSwitcher.Result) {
        switch result {
        case .overlay:
            apply(router.overlayResult(isActive: true, now: Self.now))
        case .confirmed(let window):
            let effects = router.focusConfirmed(window, now: Self.now)
            guard !effects.isEmpty else { return }
            #if DEBUG
            Self.log.notice("Switched in \(Self.now - self.switchStarted) ms")
            #endif
            apply(effects)
            if let keyboard = lastKeyboard { notify { $0.onSwitched?(keyboard) } }
        }
    }

    private func replay(_ id: UInt64) {
        guard let event = held.removeValue(forKey: id) else { return }
        event.setIntegerValueField(.eventSourceUserData, value: Self.marker << Self.idBits | Int64(id))
        event.post(tap: .cgSessionEventTap)
    }

    #if DEBUG
    /// How many presses came from each kind of keyboard and what was decided. Never which keys.
    private func count(_ source: KeySource, _ decision: Decision) {
        let origin = switch source {
        case .known(let keyboard): keyboard.isBuiltIn ? "built-in" : "external"
        case .unknown: "unknown"
        case .awaiting: "awaiting"
        }
        counts["\(origin) \(decision)", default: 0] += 1
        guard Self.now - lastCountLog > 2000 else { return }
        lastCountLog = Self.now
        let summary = counts.map { "\($0.key) \($0.value)" }.sorted().joined(separator: ", ")
        Self.log.notice("Presses so far: \(summary, privacy: .public)")
    }
    #endif

    private func noteUse(of source: KeySource) {
        guard case .known(let keyboard) = source, reportsEveryKey || keyboard != lastKeyboard else { return }
        lastKeyboard = keyboard
        notify { $0.onKeyboardUsed?(keyboard) }
    }

    // MARK: Moving between threads

    private func perform(_ work: @escaping @Sendable (RoutingEngine) -> Void) {
        guard let runLoop else { return }
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) { [self] in work(self) }
        CFRunLoopWakeUp(runLoop)
    }

    private func perform(_ work: @escaping @Sendable () -> Void) {
        perform { _ in work() }
    }

    private func notify(_ work: @escaping @MainActor (RoutingEngine) -> Void) {
        DispatchQueue.main.async { [self] in MainActor.assumeIsolated { work(self) } }
    }

    static var now: Int { Int(DispatchTime.now().uptimeNanoseconds / 1_000_000) }
}
