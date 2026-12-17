import SwiftUI

/// The connected displays, drawn the way they stand on the desk.
struct DisplayMap: View {
    var state: SetupState
    var actions: SetupActions

    var body: some View {
        GeometryReader { geometry in
            let frames = layout(in: geometry.size)
            ForEach(state.displays) { display in
                if let frame = frames[display.id] {
                    DisplayScreen(display: display, state: state, actions: actions)
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)
                }
            }
        }
    }

    /// Scales the real arrangement to fit and centres it.
    private func layout(in size: CGSize) -> [DisplayID: CGRect] {
        let union = state.displays.map(\.frame).reduce(CGRect.null) { $0.union($1) }
        guard !union.isNull, union.width > 0, union.height > 0 else { return [:] }
        // The cap keeps a single display from filling the whole window.
        let scale = min(size.width / union.width, size.height / union.height, 0.22)
        let origin = CGPoint(
            x: (size.width - union.width * scale) / 2,
            y: (size.height - union.height * scale) / 2
        )
        return Dictionary(uniqueKeysWithValues: state.displays.map { display in
            let frame = CGRect(
                x: origin.x + (display.frame.minX - union.minX) * scale,
                y: origin.y + (display.frame.minY - union.minY) * scale,
                width: display.frame.width * scale,
                height: display.frame.height * scale
            )
            return (display.id, frame.insetBy(dx: 5, dy: 5))
        })
    }
}

private struct DisplayScreen: View {
    var display: SetupState.DisplayItem
    var state: SetupState
    var actions: SetupActions
    @State private var isDropTarget = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var keyboards: [SetupState.KeyboardItem] { state.keyboards(on: display.id) }
    private var isHighlighted: Bool {
        state.routing(for: display) == .typesIntoWindow
            && keyboards.contains { $0.wasJustUsed && !state.pausedKeyboards.contains($0.id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(display.name)
                .font(.headline)
                .lineLimit(1)
            Text(state.routingText(for: display))
                .foregroundStyle(.secondary)
                .lineLimit(2)
            Spacer(minLength: 8)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(keyboards) { KeyboardChip(keyboard: $0, state: state, actions: actions) }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: isDropTarget ? .secondarySystemFill : .quaternarySystemFill), in: shape)
        .overlay { shape.strokeBorder(border, lineWidth: isDropTarget || isHighlighted ? 2 : 1) }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: isHighlighted)
        .dropDestination(for: String.self) { items, _ in
            guard let keyboard = items.first.flatMap(KeyboardID.init(dragged:)) else { return false }
            actions.bind(keyboard, display.id)
            return true
        } isTargeted: { isDropTarget = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(display.name)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 10, style: .continuous) }

    /// The accent colour always means the keyboard just used, so a drop target stays neutral.
    private var border: Color {
        if isDropTarget { return .primary }
        return isHighlighted ? .accentColor : Color(nsColor: .separatorColor)
    }
}

/// A keyboard. Drag its name to a display, or use its menu.
struct KeyboardChip: View {
    var keyboard: SetupState.KeyboardItem
    var state: SetupState
    var actions: SetupActions
    @State private var isFlashing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: keyboard.id.isBuiltIn ? "laptopcomputer" : "keyboard")
                    .foregroundStyle(keyboard.wasJustUsed ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
                    .accessibilityHidden(true)
                Text(keyboard.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if keyboard.wasJustUsed {
                    Text("Last used")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
            }
            .contentShape(Rectangle())
            .draggable(keyboard.id.dragged)
            .accessibilityElement(children: .combine)

            Divider().frame(height: 16)
            Menu {
                Picker("Display", selection: selection) {
                    ForEach(state.displays) { Text($0.name).tag(DisplayID?.some($0.id)) }
                    Text("None (types normally)").tag(DisplayID?.none)
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                Image(systemName: "chevron.down")
                    .imageScale(.small)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Choose a display")
            .accessibilityLabel("Display for \(keyboard.name)")
        }
        .padding(.leading, 8)
        .padding(.trailing, 2)
        .frame(minHeight: 26)
        .background(Color(nsColor: .tertiarySystemFill), in: shape)
        .background(Color.accentColor.opacity(isFlashing ? 0.35 : 0), in: shape)
        .overlay { shape.strokeBorder(keyboard.wasJustUsed ? Color.accentColor : .clear, lineWidth: 1.5) }
        .onChange(of: keyboard.identifications) { _, count in
            guard count > 0, !reduceMotion else { return }
            isFlashing = true
            withAnimation(.easeOut(duration: 0.45)) { isFlashing = false }
        }
        .help(keyboard.name)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 6, style: .continuous) }

    private var selection: Binding<DisplayID?> {
        Binding { keyboard.missingDisplay == nil ? keyboard.display : nil } set: { actions.bind(keyboard.id, $0) }
    }
}

extension KeyboardID {
    /// Text that stands for this keyboard while it is dragged.
    nonisolated var dragged: String {
        (try? JSONEncoder().encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    nonisolated init?(dragged text: String) {
        guard let id = try? JSONDecoder().decode(KeyboardID.self, from: Data(text.utf8)) else { return nil }
        self = id
    }
}
