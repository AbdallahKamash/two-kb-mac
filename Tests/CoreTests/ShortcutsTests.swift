import Testing
import TwoKeyboardsCore

private let command: UInt64 = 0x100000
private let option: UInt64 = 0x80000
private let shift: UInt64 = 0x20000

@Test func systemShortcutsNeverSwitch() {
    let shortcuts = SystemShortcuts(system: [])
    #expect(shortcuts.contains(Shortcut(keyCode: 48, modifiers: command)))
    #expect(shortcuts.contains(Shortcut(keyCode: 48, modifiers: command | shift)))
    #expect(shortcuts.contains(Shortcut(keyCode: 53, modifiers: command | option)))
    #expect(!shortcuts.contains(Shortcut(keyCode: 8, modifiers: command)))
}

@Test func windowCyclingDoesSwitch() {
    let cycle = Shortcut(keyCode: 50, modifiers: command)
    #expect(!SystemShortcuts(system: [cycle]).contains(cycle))
}

@Test func otherFlagsAreIgnored() {
    let spotlight = Shortcut(keyCode: 49, modifiers: command)
    let capsLockAndDeviceBits: UInt64 = 0x10000 | 0x108
    #expect(SystemShortcuts(system: [spotlight]).contains(Shortcut(keyCode: 49, modifiers: command | capsLockAndDeviceBits)))
}

private let function: UInt64 = 0x800000
private let control: UInt64 = 0x40000

@Test func globeShortcutDoesNotClaimThePlainLetter() {
    let q: UInt16 = 12
    let shortcuts = SystemShortcuts(system: [Shortcut(keyCode: q, modifiers: function)])
    #expect(!shortcuts.contains(Shortcut(keyCode: q, modifiers: 0)))
    #expect(!shortcuts.contains(Shortcut(keyCode: q, modifiers: command)))
    #expect(shortcuts.contains(Shortcut(keyCode: q, modifiers: function)))
}

@Test func unmodifiedTypingIsNeverASystemShortcut() {
    let letters = (0...50).map { UInt16($0) }
    let shortcuts = SystemShortcuts(system: Set(letters.flatMap {
        [Shortcut(keyCode: $0, modifiers: 0), Shortcut(keyCode: $0, modifiers: shift)]
    }))
    #expect(letters.allSatisfy { !shortcuts.contains(Shortcut(keyCode: $0, modifiers: 0)) })
    #expect(letters.allSatisfy { !shortcuts.contains(Shortcut(keyCode: $0, modifiers: shift)) })
}

/// Arrow and function keys always report the Globe flag, whether or not it is held.
@Test func arrowsAreOrdinaryKeysUnlessModified() {
    let leftArrow: UInt16 = 123
    let shortcuts = SystemShortcuts(system: [
        Shortcut(keyCode: leftArrow, modifiers: function), Shortcut(keyCode: leftArrow, modifiers: control),
    ])
    #expect(!shortcuts.contains(Shortcut(keyCode: leftArrow, modifiers: function)))
    #expect(!shortcuts.contains(Shortcut(keyCode: leftArrow, modifiers: function | shift)))
    #expect(shortcuts.contains(Shortcut(keyCode: leftArrow, modifiers: function | control)))
}

@Test func plainFunctionKeyShortcutStillCounts() {
    let f11 = Shortcut(keyCode: 103, modifiers: function)
    #expect(SystemShortcuts(system: [f11]).contains(f11))
}

@Test func shortcutsThatActOnAWindowDoSwitch() {
    let minimise = Shortcut(keyCode: 46, modifiers: command)
    let fullScreen = Shortcut(keyCode: 3, modifiers: function)
    let fill = Shortcut(keyCode: 3, modifiers: function | control)
    let tileLeft = Shortcut(keyCode: 123, modifiers: function | control | shift)
    let shortcuts = SystemShortcuts(system: [minimise, fullScreen, fill, tileLeft])
    for shortcut in [minimise, fullScreen, fill, tileLeft] { #expect(!shortcuts.contains(shortcut)) }
}
