import AppKit
import ApplicationServices

nonisolated struct WindowSnapshot: Sendable {
    var targets: [DisplayID: DisplayTarget] = [:]
    var focused: WindowRef?
    var focusReadAt = Int.min
    /// The app each display's keyboard would type into.
    var appNames: [DisplayID: String] = [:]
}

/// Remembers which window was last used on each display.
nonisolated final class WindowTracker: @unchecked Sendable {
    /// Called on the main thread.
    var onChange: (@MainActor (WindowSnapshot) -> Void)?

    private let queue = DispatchQueue(label: "window-tracker", qos: .userInteractive)
    private let ownPID = getpid()
    private var workspaceObservers: [NSObjectProtocol] = []
    private var timer: DispatchSourceTimer?

    // Used only on `queue`.
    private var displays: [(id: DisplayID, frame: CGRect)] = []
    private var observers: [pid_t: AXObserver] = [:]
    private var lastUsed: [DisplayID: WindowRef] = [:]
    private var everFocused: Set<WindowRef> = []
    private var isRefreshQueued = false

    @MainActor func start() {
        guard timer == nil else { return }
        let names = [
            NSWorkspace.didActivateApplicationNotification, NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification,
        ]
        workspaceObservers = names.map { name in
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                self?.setNeedsRefresh()
            }
        }
        // A safety net for apps that do not report every window change.
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 1)
        timer.setEventHandler { [weak self] in self?.refresh() }
        timer.resume()
        self.timer = timer
    }

    @MainActor func stop() {
        workspaceObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        workspaceObservers = []
        timer?.cancel()
        timer = nil
        queue.async { [self] in observers.keys.forEach(stopObserving) }
    }

    @MainActor func setDisplays(_ displays: [Display]) {
        let frames = displays.map { (id: $0.id, frame: $0.frame) }
        queue.async { [self] in
            self.displays = frames
            refresh()
        }
    }

    /// Many changes arrive together, so they share one refresh.
    func setNeedsRefresh() {
        queue.async { [self] in
            guard !isRefreshQueued else { return }
            isRefreshQueued = true
            queue.async { [self] in
                isRefreshQueued = false
                refresh()
            }
        }
    }

    private func refresh() {
        let apps = NSWorkspace.shared.runningApplications.filter { $0.processIdentifier != ownPID }
        let regular = Set(apps.filter { $0.activationPolicy == .regular }.map(\.processIdentifier))

        var watched = regular
        if let active = NSWorkspace.shared.frontmostApplication?.processIdentifier, active != ownPID { watched.insert(active) }
        for pid in observers.keys where !watched.contains(pid) { stopObserving(pid) }
        for pid in watched where observers[pid] == nil { observe(pid) }

        // Observing can block on a busy app, so read focus only after it.
        var next = WindowSnapshot()
        next.focusReadAt = RoutingEngine.now
        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if let frontmost, frontmost != ownPID, let id = AX.focusedWindow(of: AX.app(frontmost)) {
            let ref = WindowRef(pid: frontmost, token: id)
            next.focused = ref
            everFocused.insert(ref)
        }

        let windows = visibleWindows(regular: regular)
        let present = Set(windows.map(\.ref))
        everFocused = everFocused.filter { present.contains($0) || $0 == next.focused }
        if let focused = next.focused, let window = windows.first(where: { $0.ref == focused }) {
            let centre = CGPoint(x: window.frame.midX, y: window.frame.midY)
            if let display = displays.first(where: { $0.frame.contains(centre) }) { lastUsed[display.id] = focused }
        }
        for display in displays {
            let target = TargetChooser.target(on: display.frame, lastUsed: lastUsed[display.id], windowsFrontToBack: windows)
            next.targets[display.id] = target
            if case .window(let ref) = target {
                next.appNames[display.id] = windows.first { $0.ref == ref }?.appName
            }
        }

        DispatchQueue.main.async { [self] in
            MainActor.assumeIsolated { [next] in onChange?(next) }
        }
    }

    /// Windows on screen now, front to back. Minimised, hidden and other-Space windows are absent.
    private func visibleWindows(regular: Set<pid_t>) -> [WindowInfo] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { info in
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != ownPID,
                  let number = info[kCGWindowNumber as String] as? UInt64,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  info[kCGWindowAlpha as String] as? Double ?? 1 > 0 else { return nil }
            let ref = WindowRef(pid: pid, token: number)
            // Dialogs and panels sit above layer 0, and background helpers own invisible windows,
            // so both count only once they have had focus.
            let isDocumentWindow = info[kCGWindowLayer as String] as? Int == 0
                && regular.contains(pid) && frame.width > 80 && frame.height > 80
            let isOrdinary = isDocumentWindow || everFocused.contains(ref)
            return WindowInfo(
                ref: ref, appName: info[kCGWindowOwnerName as String] as? String ?? "App",
                frame: frame, isVisible: true, isOrdinary: isOrdinary
            )
        }
    }

    // MARK: Observing apps

    private func observe(_ pid: pid_t) {
        var created: AXObserver?
        let result = AXObserverCreate(pid, { _, _, _, context in
            Unmanaged<WindowTracker>.fromOpaque(context!).takeUnretainedValue().setNeedsRefresh()
        }, &created)
        guard result == .success, let observer = created else { return }
        let app = AX.app(pid)
        let context = Unmanaged.passUnretained(self).toOpaque()
        let added = [
            kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification, kAXWindowCreatedNotification,
            kAXUIElementDestroyedNotification, kAXWindowMovedNotification, kAXWindowMiniaturizedNotification,
            kAXWindowDeminiaturizedNotification,
        ].map { AXObserverAddNotification(observer, app, $0 as CFString, context) }
        // An app that is still launching refuses at first. The next refresh tries again.
        guard added.contains(.success) else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        observers[pid] = observer
    }

    private func stopObserving(_ pid: pid_t) {
        guard let observer = observers.removeValue(forKey: pid) else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }
}
