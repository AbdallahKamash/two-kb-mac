import Carbon.HIToolbox
import CoreGraphics

nonisolated extension SystemShortcuts {
    /// The keyboard shortcuts currently turned on in System Settings.
    static func current() -> SystemShortcuts {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr,
              let entries = list?.takeRetainedValue() as? [[String: Any]] else { return SystemShortcuts(system: []) }
        return SystemShortcuts(system: Set(entries.compactMap { entry in
            guard entry[kHISymbolicHotKeyEnabled as String] as? Bool == true,
                  let code = entry[kHISymbolicHotKeyCode as String] as? Int, (0..<0xFFFF).contains(code),
                  let carbon = entry[kHISymbolicHotKeyModifiers as String] as? Int else { return nil }
            var modifiers: UInt64 = 0
            if carbon & cmdKey != 0 { modifiers |= Shortcut.command }
            if carbon & optionKey != 0 { modifiers |= Shortcut.option }
            if carbon & controlKey != 0 { modifiers |= Shortcut.control }
            if carbon & shiftKey != 0 { modifiers |= Shortcut.shift }
            // Carbon's own bit for the Globe key.
            if carbon & Int(kEventKeyModifierFnMask) != 0 { modifiers |= Shortcut.function }
            return Shortcut(keyCode: UInt16(code), modifiers: modifiers)
        }))
    }
}
