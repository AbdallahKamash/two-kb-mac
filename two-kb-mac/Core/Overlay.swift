nonisolated public struct ScreenWindow: Equatable, Sendable {
    public var pid: Int32
    public var id: UInt64
    public var layer: Int

    public init(pid: Int32, id: UInt64, layer: Int) {
        self.pid = pid
        self.id = id
        self.layer = layer
    }
}

/// Spotlight and launchers float above other windows and take keys while another app stays
/// frontmost. The window that has focus gives them away: the menu bar floats too, but has none.
nonisolated public enum Overlay {
    /// The apps worth asking, since asking every app would be slow.
    public static func candidates(windows: [ScreenWindow], frontmost: Int32?) -> Set<Int32> {
        Set(windows.filter { $0.layer > 0 && $0.pid != frontmost }.map(\.pid))
    }

    public static func isActive(
        windows: [ScreenWindow], frontmost: Int32?, focusedWindow: (Int32) -> UInt64?
    ) -> Bool {
        candidates(windows: windows, frontmost: frontmost).contains { pid in
            guard let focused = focusedWindow(pid) else { return false }
            return windows.contains { $0.pid == pid && $0.id == focused && $0.layer > 0 }
        }
    }
}
