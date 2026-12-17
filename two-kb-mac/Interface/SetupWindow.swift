import SwiftUI

/// The setup window: permissions first, then the map of displays and keyboards.
struct SetupWindow: View {
    static let id = "setup"

    var state: SetupState
    var actions: SetupActions

    var body: some View {
        Group {
            if state.permissions.allGranted {
                desk
            } else {
                FirstRun(permissions: state.permissions)
            }
        }
        .frame(minWidth: 600, minHeight: 360)
        .toolbar {
            if state.permissions.allGranted {
                ToolbarItem(placement: .primaryAction) {
                    Toggle("Switch displays by keyboard", isOn: Binding(get: { state.isOn }, set: actions.setOn))
                        .toggleStyle(.switch)
                        .help("Switch displays by keyboard")
                }
            }
        }
    }

    private var desk: some View {
        VStack(alignment: .leading, spacing: 16) {
            StatusBanner(copy: StatusCopy(state), actions: actions)
            DisplayMap(state: state, actions: actions)
                .frame(minHeight: 180)
            shelf
        }
        .padding(20)
    }

    @ViewBuilder private var shelf: some View {
        let waiting = state.keyboardsWithoutDisplay
        VStack(alignment: .leading, spacing: 8) {
            if !waiting.isEmpty {
                Text("No display, types normally").font(.headline)
                ForEach(waiting) { keyboard in
                    HStack(spacing: 8) {
                        KeyboardChip(keyboard: keyboard, state: state, actions: actions)
                        if let display = keyboard.missingDisplay {
                            Text("\(display) isn’t connected").foregroundStyle(.secondary)
                        }
                    }
                }
            }
            ForEach(state.missingKeyboards, id: \.keyboard) { binding in
                HStack(spacing: 8) {
                    Text("\(binding.keyboardName) isn’t connected. It will type into \(binding.displayName) again when it is.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Forget") { actions.bind(binding.keyboard, nil) }
                        .buttonStyle(.link)
                        .accessibilityLabel("Forget \(binding.keyboardName)")
                }
            }
            if let hint {
                Text(hint)
                    .foregroundStyle(.secondary)
                    .padding(.top, waiting.isEmpty && state.missingKeyboards.isEmpty ? 0 : 4)
            }
        }
    }

    private var hint: String? {
        if case .karabinerConflict = state.status { return nil }
        return state.keyboards.isEmpty
            ? "No keyboard found. Connect one, or press a key on it."
            : "Press a key on any keyboard to see which one it is. Drag it to a display, or use its menu."
    }
}

private struct StatusBanner: View {
    var copy: StatusCopy
    var actions: SetupActions

    var body: some View {
        if copy.needsAttention || copy.detail != nil {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: copy.symbol)
                    .foregroundStyle(copy.needsAttention ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(copy.title).fontWeight(.semibold)
                    if let detail = copy.detail {
                        Text(detail)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 12)
                if let keyboard = copy.resumes {
                    Button("Resume Switching") { actions.resume(keyboard) }
                }
            }
            .accessibilityElement(children: .contain)
        }
    }
}
