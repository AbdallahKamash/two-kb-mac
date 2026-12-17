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
