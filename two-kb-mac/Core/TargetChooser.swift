import CoreGraphics

nonisolated public struct WindowInfo: Equatable, Sendable {
    public var ref: WindowRef
    public var appName: String
    public var frame: CGRect
    public var isVisible: Bool
    /// A normal document or app window, not a panel, menu or the desktop.
    public var isOrdinary: Bool

    public init(ref: WindowRef, appName: String, frame: CGRect, isVisible: Bool, isOrdinary: Bool) {
        self.ref = ref
        self.appName = appName
        self.frame = frame
        self.isVisible = isVisible
        self.isOrdinary = isOrdinary
    }
}

/// Picks the window that a display's keyboard types into.
nonisolated public enum TargetChooser {
    public static func target(on display: CGRect, lastUsed: WindowRef?, windowsFrontToBack: [WindowInfo]) -> DisplayTarget {
        let candidates = windowsFrontToBack.filter { window in
            window.isVisible && window.isOrdinary
                && display.contains(CGPoint(x: window.frame.midX, y: window.frame.midY))
        }
        guard let chosen = candidates.first(where: { $0.ref == lastUsed }) ?? candidates.first else { return .noWindow }
        return .window(chosen.ref)
    }
}
