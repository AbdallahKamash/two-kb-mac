import SwiftUI

/// A plain menu to try the routing with. The finished interface replaces it.
struct ContentView: View {
    @Bindable var model: AppModel

    var body: some View {
        Text(summary)
        if !model.permissions.accessibility {
            Button("Allow Accessibility…") { Permissions.requestAccessibility() }
        }
        if !model.permissions.inputMonitoring {
            Button("Allow Input Monitoring…") { Permissions.requestInputMonitoring() }
        }
        Toggle("On", isOn: $model.isOn)
        Divider()
        ForEach(model.keyboards, id: \.id) { keyboard in
            Picker(keyboard.name, selection: selection(for: keyboard)) {
                Text("Types normally").tag(DisplayID?.none)
                ForEach(model.displays) { display in
                    Text(display.name).tag(DisplayID?.some(display.id))
                }
            }
        }
        ForEach(model.displays) { display in
            Text("\(display.name): \(model.targetAppName(for: display.id) ?? "no window")")
        }
        Divider()
        Button("Quit Two Keyboards") { NSApp.terminate(nil) }
    }

    private var summary: String {
        switch model.status {
        case .needsPermission: "Needs permission"
        case .paused: "Paused"
        case .karabinerConflict(let names): "Karabiner controls \(names.formatted())"
        case .secureInput: "A password field is active"
        case .problem(.noWindow): "No window on that display"
        case .problem(.switchFailed): "Could not switch windows"
        case .problem(.bindingPaused): "A keyboard was paused after failed switches"
        case .notSetUp: "Choose a display for each keyboard"
        case .on: "On"
        }
    }

    private func selection(for keyboard: Keyboard) -> Binding<DisplayID?> {
        Binding {
            model.bindings.display(for: keyboard.id)
        } set: { id in
            if let display = model.displays.first(where: { $0.id == id }) {
                model.bind(keyboard, to: display)
            } else {
                model.unbind(keyboard.id)
            }
        }
    }
}
