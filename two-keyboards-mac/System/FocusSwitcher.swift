import AppKit
import ApplicationServices
import Foundation

/// Moves keyboard focus to a window and reports when it has really arrived.
nonisolated final class FocusSwitcher: @unchecked Sendable {
    enum Result: Equatable, Sendable {
        case confirmed(WindowRef)
        /// Spotlight, a launcher or an open menu is taking the keys, so focus was left alone.
        case overlay
    }

    private static let pollInterval = 0.005
    private static let giveUpAfter = 0.6

    private let queue = DispatchQueue(label: "focus-switcher", qos: .userInteractive)
    private let lock = NSLock()
    private var generation = 0

    /// Calls back only on success or an overlay. The router handles silence as a timeout.
    func focus(_ window: WindowRef, completion: @escaping @Sendable (Result) -> Void) {
        let request = nextGeneration()
        queue.async { [self] in
            guard isCurrent(request) else { return }
            if isOverlayActive(target: window.token) { return completion(.overlay) }
            guard isCurrent(request) else { return }
            let app = AX.app(window.pid)
            if let element = AX.window(window.token, of: app) {
                AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
                AXUIElementPerformAction(element, kAXRaiseAction as CFString)
            }
            AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue)

            let deadline = Date().addingTimeInterval(Self.giveUpAfter)
            while isCurrent(request), Date() < deadline {
                if AX.isFrontmost(app) == true, AX.focusedWindow(of: app) == window.token {
                    return completion(.confirmed(window))
                }
                Thread.sleep(forTimeInterval: Self.pollInterval)
            }
        }
    }

    func checkOverlay(completion: @escaping @Sendable (Bool) -> Void) {
        let request = nextGeneration()
        queue.async { [self] in
            guard isCurrent(request) else { return }
            completion(isOverlayActive(target: nil))
        }
    }

    func cancel() {
        _ = nextGeneration()
    }

    private func nextGeneration() -> Int {
        lock.withLock {
            generation += 1
            return generation
        }
    }

    private func isCurrent(_ request: Int) -> Bool {
        lock.withLock { generation == request }
    }

    /// Checks twice, because the two facts it compares can disagree for a moment while
    /// one app takes over from another.
    private func isOverlayActive(target: UInt64?) -> Bool {
        guard looksLikeOverlay(target: target) else { return false }
        Thread.sleep(forTimeInterval: 0.01)
        return looksLikeOverlay(target: target)
    }

    /// The system-wide "which app has focus" query is not used, because it fails on macOS 27.
    private func looksLikeOverlay(target: UInt64?) -> Bool {
        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if let frontmost, isMenuOpen(in: AX.app(frontmost)) { return true }
        let list = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        let windows = list.compactMap { info -> ScreenWindow? in
            guard let pid = info[kCGWindowOwnerPID as String] as? Int32, pid != getpid(),
                  let id = info[kCGWindowNumber as String] as? UInt64,
                  let layer = info[kCGWindowLayer as String] as? Int else { return nil }
            return ScreenWindow(pid: pid, id: id, layer: layer)
        }
        return Overlay.isActive(windows: windows, frontmost: frontmost, target: target) { AX.focusedWindow(of: AX.app($0)) }
    }

    private func isMenuOpen(in app: AXUIElement) -> Bool {
        guard let focused = AX.element(app, kAXFocusedUIElementAttribute), let role = AX.role(focused) else { return false }
        return [kAXMenuRole, kAXMenuItemRole, kAXMenuBarItemRole].contains(role)
    }
}
