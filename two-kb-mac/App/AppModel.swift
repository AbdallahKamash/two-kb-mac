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

    var isOn: Bool {
        didSet {
            defaults.set(isOn, forKey: "isOn")
            updateRouting()
        }
    }

    /// Either keyboard can operate the setup window, so routing stops while it is in use.
    var isSetupWindowActive = false {
        didSet { updateRouting() }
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
        bindings.set(KeyboardBinding(
            keyboard: keyboard.id, keyboardName: keyboard.name, display: display.id, displayName: display.name
        ))
        bindingsChanged()
    }

    func unbind(_ keyboard: KeyboardID) {
        bindings.remove(keyboard)
        bindingsChanged()
    }

    func resume(_ keyboard: KeyboardID) {
        problems.resumed(keyboard)
        engine.resume(keyboard)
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
        }
        engine.onKeyboardUsed = { [weak self] in self?.lastUsedKeyboard = $0 }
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
            bindings: Dictionary(bindings.all.map { ($0.keyboard, $0.display) }, uniquingKeysWith: { $1 }),
            targets: windows.targets.filter { connected.contains($0.key) },
            focused: windows.focused
        ))
    }
}
