import SwiftUI

struct MenuContent: View {
    var state: SetupState
    var actions: SetupActions
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let copy = StatusCopy(state)
        if copy.needsAttention {
            Button(action: openSetup) {
                Text(copy.title)
                if let detail = copy.detail { Text(detail) }
            }
            if let keyboard = copy.resumes {
                Button("Resume Switching") { actions.resume(keyboard) }
            }
            Divider()
        }

        Toggle("Switch Displays by Keyboard", isOn: Binding(get: { state.isOn }, set: actions.setOn))
            .disabled(state.status == .needsPermission)
        Divider()

        ForEach(state.displays) { display in
            let keyboards = state.keyboards(on: display.id)
            if !keyboards.isEmpty {
                Button(action: openSetup) {
                    Text(keyboards.map(\.name).formatted())
                    Text("\(display.name), types into \(display.appName ?? "nothing: no window open")")
                }
            }
        }
        Button("Set Up Keyboards…", action: openSetup)
        Divider()
        Button("Quit Two Keyboards") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    private func openSetup() {
        openWindow(id: SetupWindow.id)
        NSApp.activate()
    }
}
