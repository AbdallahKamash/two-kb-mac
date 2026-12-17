nonisolated public struct Shortcut: Hashable, Sendable {
    public static let command: UInt64 = 0x100000
    public static let option: UInt64 = 0x80000
    public static let control: UInt64 = 0x40000
    public static let shift: UInt64 = 0x20000

    public let keyCode: UInt16
    public let modifiers: UInt64

    /// Keeps only Command, Option, Control and Shift from a CGEvent's flags.
    public init(keyCode: UInt16, modifiers: UInt64) {
        self.keyCode = keyCode
        self.modifiers = modifiers & (Self.command | Self.option | Self.control | Self.shift)
    }
}

/// Shortcuts that belong to macOS rather than to a window, so they never move focus.
nonisolated public struct SystemShortcuts: Sendable {
    /// App switching and Force Quit, which macOS does not list with its other shortcuts.
    private static let always: Set<Shortcut> = [
        Shortcut(keyCode: 48, modifiers: Shortcut.command),
        Shortcut(keyCode: 48, modifiers: Shortcut.command | Shortcut.shift),
        Shortcut(keyCode: 53, modifiers: Shortcut.command | Shortcut.option),
    ]
    /// Command-` cycles the windows of one app, so it should act on the bound display.
    private static let never: Set<Shortcut> = [
        Shortcut(keyCode: 50, modifiers: Shortcut.command),
        Shortcut(keyCode: 50, modifiers: Shortcut.command | Shortcut.shift),
    ]

    private let shortcuts: Set<Shortcut>

    public init(system: Set<Shortcut>) {
        shortcuts = system.union(Self.always).subtracting(Self.never)
    }

    public func contains(_ shortcut: Shortcut) -> Bool {
        shortcuts.contains(shortcut)
    }
}
