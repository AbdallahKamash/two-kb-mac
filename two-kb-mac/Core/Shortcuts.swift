nonisolated public struct Shortcut: Hashable, Sendable {
    public static let command: UInt64 = 0x100000
    public static let option: UInt64 = 0x80000
    public static let control: UInt64 = 0x40000
    public static let shift: UInt64 = 0x20000
    /// The Globe key.
    public static let function: UInt64 = 0x800000

    public let keyCode: UInt16
    public let modifiers: UInt64

    /// Arrows, F-keys and their neighbours, which report the Globe flag even when it is not held.
    private static let alwaysFunction: Set<UInt16> = [
        123, 124, 125, 126, 114, 115, 116, 117, 119, 121,
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
    ]
    private static let functionKeys: Set<UInt16> = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
    ]

    /// Typing, or moving the cursor, rather than a command.
    fileprivate var isPlainKey: Bool {
        modifiers & ~Self.shift == 0 && !Self.functionKeys.contains(keyCode)
    }

    /// Keeps only Command, Option, Control, Shift and Globe from a CGEvent's flags.
    public init(keyCode: UInt16, modifiers: UInt64) {
        self.keyCode = keyCode
        var kept = modifiers & (Self.command | Self.option | Self.control | Self.shift | Self.function)
        if Self.alwaysFunction.contains(keyCode) { kept &= ~Self.function }
        self.modifiers = kept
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
    /// macOS lists these too, but they act on a window, so they belong to the bound display:
    /// cycling an app's windows, minimising, full screen and tiling.
    private static let never: Set<Shortcut> = {
        let tiling = Shortcut.function | Shortcut.control
        var shortcuts: Set<Shortcut> = [
            Shortcut(keyCode: 50, modifiers: Shortcut.command),
            Shortcut(keyCode: 50, modifiers: Shortcut.command | Shortcut.shift),
            Shortcut(keyCode: 46, modifiers: Shortcut.command),
            Shortcut(keyCode: 46, modifiers: Shortcut.command | Shortcut.option),
            Shortcut(keyCode: 3, modifiers: Shortcut.function),
            Shortcut(keyCode: 3, modifiers: tiling),
            Shortcut(keyCode: 8, modifiers: tiling),
            Shortcut(keyCode: 15, modifiers: tiling),
        ]
        for arrow in UInt16(123)...126 {
            shortcuts.insert(Shortcut(keyCode: arrow, modifiers: tiling | Shortcut.shift))
            shortcuts.insert(Shortcut(keyCode: arrow, modifiers: tiling | Shortcut.option))
            shortcuts.insert(Shortcut(keyCode: arrow, modifiers: tiling | Shortcut.option | Shortcut.shift))
        }
        return shortcuts
    }()

    private let shortcuts: Set<Shortcut>

    public init(system: Set<Shortcut>) {
        shortcuts = system.filter { !$0.isPlainKey }.union(Self.always).subtracting(Self.never)
    }

    public func contains(_ shortcut: Shortcut) -> Bool {
        shortcuts.contains(shortcut)
    }
}
