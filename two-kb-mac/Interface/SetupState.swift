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
        /// Goes up with every press while setting up.
        var identifications = 0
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
    var pausedKeyboards: Set<KeyboardID> = []

    func keyboards(on display: DisplayID) -> [KeyboardItem] {
        keyboards.filter { $0.display == display && $0.missingDisplay == nil }
    }

    func routing(for display: DisplayItem) -> DisplayRouting {
        .current(
            status: status, keyboards: keyboards(on: display.id).map(\.id),
            pausedKeyboards: pausedKeyboards, hasWindow: display.appName != nil
        )
    }

    /// The one line that says where typing for a display goes. The menu and the map share it.
    func routingText(for display: DisplayItem) -> String {
        switch routing(for: display) {
        case .typesIntoWindow: "Types into \(display.appName ?? "its window")"
        case .noWindow: "No window to type into"
        case .noKeyboard: "No keyboard"
        case .paused: "Switching is paused"
        case .passwordField: "Waiting for the password field"
        case .waitingForKarabiner: "Waiting for Karabiner"
        case .typesNormally: "Types normally for now"
        }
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
        let matched = matchedBindings
        let matchedKeyboards = Set(matched.values.map(\.keyboard))
        return SetupState(
            status: status,
            isOn: isOn,
            permissions: permissions,
            displays: displays.map {
                SetupState.DisplayItem(id: $0.id, name: $0.name, frame: $0.frame, appName: targetAppName(for: $0.id))
            },
            keyboards: keyboards.map { keyboard in
                let binding = matched[keyboard.id]
                return SetupState.KeyboardItem(
                    id: keyboard.id, name: keyboard.name, display: binding?.display,
                    missingDisplay: binding.flatMap { connected.contains($0.display) ? nil : $0.displayName },
                    wasJustUsed: lastUsedKeyboard == keyboard.id,
                    identifications: lastUsedKeyboard == keyboard.id ? identifications : 0
                )
            },
            // During a conflict the keyboards are connected, only hidden behind Karabiner.
            missingKeyboards: karabinerConflict.isEmpty
                ? bindings.all.filter { !matchedKeyboards.contains($0.keyboard) } : [],
            pausedKeyboards: problems.pausedKeyboards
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
