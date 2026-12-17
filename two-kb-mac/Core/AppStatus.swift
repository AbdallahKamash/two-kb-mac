/// The one thing the menu, its icon and the setup window should say. Most important first.
nonisolated public enum AppStatus: Equatable, Sendable {
    case needsPermission
    case paused
    case karabinerConflict([String])
    case secureInput
    case problem(Problem)
    case notSetUp
    case on

    public static func current(
        permitted: Bool, isOn: Bool, conflict: [String], secureInput: Bool, problem: Problem?, hasBindings: Bool
    ) -> AppStatus {
        if !permitted { return .needsPermission }
        if !isOn { return .paused }
        if !conflict.isEmpty { return .karabinerConflict(conflict) }
        if secureInput { return .secureInput }
        if let problem { return .problem(problem) }
        return hasBindings ? .on : .notSetUp
    }
}

/// Keeps a problem visible until it no longer applies.
nonisolated public struct ProblemLog: Equatable, Sendable {
    private var paused: [KeyboardID] = []
    private var latest: Problem?

    public init() {}

    public var pausedKeyboards: Set<KeyboardID> { Set(paused) }

    public var current: Problem? {
        paused.first.map(Problem.bindingPaused) ?? latest
    }

    public mutating func report(_ problem: Problem) {
        if case .bindingPaused(let keyboard) = problem {
            latest = nil
            if !paused.contains(keyboard) { paused.append(keyboard) }
        } else {
            latest = problem
        }
    }

    public mutating func switched(_ keyboard: KeyboardID) {
        latest = nil
    }

    public mutating func windowAvailable(on displays: Set<DisplayID>) {
        if case .noWindow(let display) = latest, displays.contains(display) { latest = nil }
    }

    public mutating func resumed(_ keyboard: KeyboardID) {
        paused.removeAll { $0 == keyboard }
    }
}

/// Where typing meant for one display goes right now.
nonisolated public enum DisplayRouting: Equatable, Sendable {
    case typesIntoWindow
    case noWindow
    case noKeyboard
    case paused
    case passwordField
    case waitingForKarabiner
    case typesNormally

    public static func current(
        status: AppStatus, keyboards: [KeyboardID], pausedKeyboards: Set<KeyboardID>, hasWindow: Bool
    ) -> DisplayRouting {
        if case .karabinerConflict = status { return .waitingForKarabiner }
        if keyboards.isEmpty { return .noKeyboard }
        if status == .paused || status == .needsPermission { return .paused }
        if status == .secureInput { return .passwordField }
        if pausedKeyboards.isSuperset(of: keyboards) { return .typesNormally }
        return hasWindow ? .typesIntoWindow : .noWindow
    }
}
