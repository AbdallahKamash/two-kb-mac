import AppKit

struct Display: Equatable, Identifiable {
    var id: DisplayID
    var name: String
    /// Global coordinates with the origin at the top left, as windows use.
    var frame: CGRect
    var isBuiltIn: Bool
}

/// The displays that can show windows now. A closed lid or the second half of a mirrored
/// pair is absent, so its keyboard types normally.
@MainActor final class DisplayMonitor {
    private(set) var displays: [Display] = []
    var onChange: (([Display]) -> Void)?
    private var observer: NSObjectProtocol?

    init() {
        displays = Self.read()
        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func refresh() {
        let current = Self.read()
        guard current != displays else { return }
        displays = current
        onChange?(current)
    }

    private static func read() -> [Display] {
        NSScreen.screens.compactMap { screen in
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            guard let number = screen.deviceDescription[key] as? CGDirectDisplayID,
                  CGDisplayIsAsleep(number) == 0,
                  let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue(),
                  let text = CFUUIDCreateString(nil, uuid) as String? else { return nil }
            return Display(
                id: DisplayID(uuid: text), name: screen.localizedName,
                frame: CGDisplayBounds(number), isBuiltIn: CGDisplayIsBuiltin(number) != 0
            )
        }
    }
}
