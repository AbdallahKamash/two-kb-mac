import Foundation

/// What each status says, and what can be done about it.
struct StatusCopy: Equatable {
    var title: String
    var detail: String?
    var symbol: String
    var needsAttention = false
    /// Set when the fix is to resume this keyboard.
    var resumes: KeyboardID?

    init(_ state: SetupState) {
        switch state.status {
        case .needsPermission:
            title = "Two Keyboards needs permission"
            detail = "Open setup to allow it."
            symbol = "exclamationmark.triangle.fill"
            needsAttention = true
        case .paused:
            title = "Paused"
            detail = "Every keyboard types normally."
            symbol = "pause.circle"
        case .karabinerConflict(let names):
            title = "Karabiner is combining your keyboards"
            detail = "\(names.formatted()) look like one keyboard to other apps. In Karabiner-Elements, open Devices "
                + "and turn off “Modify events” for one of them."
            symbol = "exclamationmark.triangle.fill"
            needsAttention = true
        case .secureInput:
            title = "A password field is active"
            detail = "macOS hides keys from other apps, so both keyboards type into that field until you leave it."
            symbol = "exclamationmark.triangle.fill"
            needsAttention = true
        case .problem(.noWindow(let display)):
            title = "No window on \(state.name(of: display))"
            detail = "Open a window there to type into it."
            symbol = "exclamationmark.triangle.fill"
            needsAttention = true
        case .problem(.switchFailed(let keyboard)):
            title = "The app didn’t respond"
            detail = "What you typed on \(state.name(of: keyboard)) was dropped. Type again to retry."
            symbol = "exclamationmark.triangle.fill"
            needsAttention = true
        case .problem(.bindingPaused(let keyboard)):
            title = "\(state.name(of: keyboard)) types normally for now"
            detail = "Switching failed three times in a row."
            symbol = "exclamationmark.triangle.fill"
            needsAttention = true
            resumes = keyboard
        case .notSetUp:
            title = "No keyboard has a display yet"
            detail = nil
            symbol = "keyboard"
        case .on:
            title = "On"
            detail = nil
            symbol = "keyboard.fill"
        }
    }
}
