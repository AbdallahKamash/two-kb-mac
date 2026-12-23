import Accessibility
import AppKit
import Carbon.HIToolbox
import Observation

/// Everything the interface shows, and the link between the system parts and the router.
@MainActor @Observable final class AppModel {
    private(set) var permissions = Permissions.current()
    private(set) var keyboards: [Keyboard] = []
    private(set) var karabinerConflict: [String] = []
    private(set) var displays: [Display] = []
    private(set) var bindings = Bindings()
    private(set) var windows = WindowSnapshot()
    private(set) var isSecureInputOn = false
    private(set) var problems = ProblemLog()
    private(set) var lastUsedKeyboard: KeyboardID?
    /// Counts presses while setting up, so that pressing the same keyboard again still shows.
    private(set) var identifications = 0

    var isOn: Bool {
        didSet {
            defaults.set(isOn, forKey: "isOn")
            updateRouting()
        }
    }

    /// Either keyboard can operate the setup window, so routing stops while it is in use.
    var isSetupWindowActive = false {
        didSet {
            engine.setReportsEveryKey(isSetupWindowActive)
            updateRouting()
        }
    }

    var status: AppStatus {
        .current(
            permitted: permissions.allGranted, isOn: isOn, conflict: karabinerConflict,
            secureInput: isSecureInputOn, problem: problems.current, hasBindings: !bindings.all.isEmpty
        )
    }

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private let store = BindingStore()
    @ObservationIgnored private let displayMonitor = DisplayMonitor()
    @ObservationIgnored private let tracker = WindowTracker()
    @ObservationIgnored private let engine = RoutingEngine()
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var ticks = 0

    init() {
        isOn = defaults.object(forKey: "isOn") as? Bool ?? true
        bindings = store.load()
        displays = displayMonitor.displays
        connect()
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.displayMonitor.refresh()
                self?.engine.ensureEnabled()
            }
        }
        check()
    }

    // MARK: Actions

    func bind(_ keyboard: Keyboard, to display: Display) {
        if let old = matchedBindings[keyboard.id] { bindings.remove(old.keyboard) }
        bindings.set(KeyboardBinding(
            keyboard: keyboard.id, keyboardName: keyboard.name, display: display.id, displayName: display.name
        ))
        bindingsChanged()
    }

    func unbind(_ keyboard: KeyboardID) {
        bindings.remove(matchedBindings[keyboard]?.keyboard ?? keyboard)
        bindingsChanged()
    }

    func resume(_ keyboard: KeyboardID) {
        problems.resumed(keyboard)
        engine.resume(keyboard)
    }

    /// Saved bindings, by the connected keyboard each belongs to.
    var matchedBindings: [KeyboardID: KeyboardBinding] {
        bindings.matched(to: keyboards.map(\.id))
    }

    func targetAppName(for display: DisplayID) -> String? {
        windows.appNames[display]
    }

    // MARK: Keeping up with the system

    private func connect() {
        displayMonitor.onChange = { [weak self] displays in
            self?.displays = displays
            self?.tracker.setDisplays(displays)
            self?.updateRouting()
        }
        tracker.onChange = { [weak self] snapshot in
            guard let self else { return }
            windows = snapshot
            problems.windowAvailable(on: Set(snapshot.targets.filter { $0.value != .noWindow }.keys))
            updateRouting()
        }
        engine.onCatalogue = { [weak self] catalogue in
            self?.keyboards = catalogue.keyboards
            self?.karabinerConflict = catalogue.karabinerConflict
            self?.updateRouting()
        }
        engine.onKeyboardUsed = { [weak self] in self?.noteUse(of: $0) }
        engine.onProblem = { [weak self] in self?.problems.report($0) }
        engine.onSwitched = { [weak self] in self?.problems.switched($0) }
    }

    private func check() {
        let current = Permissions.current()
        if current != permissions { permissions = current }
        let isSecure = IsSecureEventInputEnabled()
        if isSecure != isSecureInputOn { isSecureInputOn = isSecure }

        if permissions.allGranted, !isRunning {
            isRunning = engine.start()
            if isRunning {
                problems = ProblemLog()
                tracker.start()
                tracker.setDisplays(displays)
                engine.update(SystemShortcuts.current())
                updateRouting()
            }
        } else if !permissions.allGranted, isRunning {
            engine.stop()
            tracker.stop()
            isRunning = false
            keyboards = []
            karabinerConflict = []
        }
        guard isRunning else { return }
        engine.ensureEnabled()
        ticks += 1
        if ticks.isMultiple(of: 10) { engine.update(SystemShortcuts.current()) }
    }

    private func bindingsChanged() {
        store.save(bindings)
        updateRouting()
    }

    private func updateRouting() {
        let connected = Set(displays.map(\.id))
        engine.update(RouterEnvironment(
            isActive: isOn && !isSetupWindowActive && permissions.allGranted,
            bindings: matchedBindings.mapValues(\.display),
            targets: windows.targets.filter { connected.contains($0.key) },
            focused: windows.focused,
            focusReadAt: windows.focusReadAt
        ))
    }

    private func noteUse(of keyboard: KeyboardID) {
        let isChange = keyboard != lastUsedKeyboard
        lastUsedKeyboard = keyboard
        guard isSetupWindowActive else { return }
        identifications += 1
        if isChange, let name = keyboards.first(where: { $0.id == keyboard })?.name {
            AccessibilityNotification.Announcement(name).post()
        }
    }
}
