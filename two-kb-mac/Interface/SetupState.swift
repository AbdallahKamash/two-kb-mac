import Foundation

/// Everything the menu and setup window draw, as plain values.
struct SetupState: Equatable {
    struct KeyboardItem: Equatable, Identifiable {
        var id: KeyboardID
        var name: String
        var display: DisplayID?
        /// The bound display's name when that display is not connected.
        var missingDisplay: String?
        var wasJustUsed = false
    }

    struct DisplayItem: Equatable, Identifiable {
        var id: DisplayID
        var name: String
        var frame: CGRect
        var appName: String?
    }

    var status: AppStatus
    var isOn = true
    var permissions = Permissions(accessibility: true, inputMonitoring: true)
    var displays: [DisplayItem] = []
    var keyboards: [KeyboardItem] = []
    /// Bindings whose keyboard is not connected.
    var missingKeyboards: [KeyboardBinding] = []

    func keyboards(on display: DisplayID) -> [KeyboardItem] {
        keyboards.filter { $0.display == display && $0.missingDisplay == nil }
    }

    var keyboardsWithoutDisplay: [KeyboardItem] {
        keyboards.filter { $0.display == nil || $0.missingDisplay != nil }
    }

    func name(of keyboard: KeyboardID) -> String {
        keyboards.first { $0.id == keyboard }?.name
            ?? missingKeyboards.first { $0.keyboard == keyboard }?.keyboardName
            ?? "That keyboard"
    }

    func name(of display: DisplayID) -> String {
        displays.first { $0.id == display }?.name ?? "That display"
    }
}

struct SetupActions {
    var bind: (KeyboardID, DisplayID?) -> Void = { _, _ in }
    var resume: (KeyboardID) -> Void = { _ in }
    var setOn: (Bool) -> Void = { _ in }
}

extension AppModel {
    var setupState: SetupState {
        let connected = Set(displays.map(\.id))
        let present = Set(keyboards.map(\.id))
        return SetupState(
            status: status,
            isOn: isOn,
            permissions: permissions,
            displays: displays.map {
                SetupState.DisplayItem(id: $0.id, name: $0.name, frame: $0.frame, appName: targetAppName(for: $0.id))
            },
            keyboards: keyboards.map { keyboard in
                let binding = bindings.all.first { $0.keyboard == keyboard.id }
                return SetupState.KeyboardItem(
                    id: keyboard.id, name: keyboard.name, display: binding?.display,
                    missingDisplay: binding.flatMap { connected.contains($0.display) ? nil : $0.displayName },
                    wasJustUsed: lastUsedKeyboard == keyboard.id
                )
            },
            missingKeyboards: bindings.all.filter { !present.contains($0.keyboard) }
        )
    }

    var setupActions: SetupActions {
        SetupActions(
            bind: { [weak self] keyboard, display in self?.bind(keyboard, to: display) },
            resume: { [weak self] in self?.resume($0) },
            setOn: { [weak self] in self?.isOn = $0 }
        )
    }

    private func bind(_ id: KeyboardID, to displayID: DisplayID?) {
        guard let displayID else { return unbind(id) }
        guard let keyboard = keyboards.first(where: { $0.id == id }),
              let display = displays.first(where: { $0.id == displayID }) else { return }
        bind(keyboard, to: display)
    }
}
