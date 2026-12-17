nonisolated public enum KeySource: Equatable, Sendable {
    case known(KeyboardID)
    case unknown
    /// The keyboard has not been identified yet, but may be within a few milliseconds.
    case awaiting
}

/// One keyboard event. It deliberately carries no key code.
nonisolated public struct Key: Equatable, Sendable {
    public enum Kind: Sendable { case down, `repeat`, up, modifiers }

    public var id: UInt64
    public var kind: Kind
    public var source: KeySource
    public var isSystemShortcut: Bool

    public init(id: UInt64, kind: Kind, source: KeySource, isSystemShortcut: Bool) {
        self.id = id
        self.kind = kind
        self.source = source
        self.isSystemShortcut = isSystemShortcut
    }
}

nonisolated public enum DisplayTarget: Equatable, Sendable {
    case window(WindowRef)
    case noWindow
}

nonisolated public struct RouterEnvironment: Equatable, Sendable {
    /// On, permitted, and the setup window is not in use.
    public var isActive: Bool
    public var bindings: [KeyboardID: DisplayID]
    /// A disconnected display has no entry.
    public var targets: [DisplayID: DisplayTarget]
    public var focused: WindowRef?

    public init(
        isActive: Bool = false, bindings: [KeyboardID: DisplayID] = [:],
        targets: [DisplayID: DisplayTarget] = [:], focused: WindowRef? = nil
    ) {
        self.isActive = isActive
        self.bindings = bindings
        self.targets = targets
        self.focused = focused
    }
}

nonisolated public enum Decision: Equatable, Sendable { case pass, hold, discard }

nonisolated public enum Problem: Equatable, Sendable {
    case noWindow(DisplayID)
    case switchFailed(KeyboardID)
    case bindingPaused(KeyboardID)
}

nonisolated public enum Effect: Equatable, Sendable {
    case focus(WindowRef)
    case checkOverlay
    case replay([UInt64])
    case discard([UInt64])
    case beep
    case problem(Problem)
}

/// Decides what happens to every key. It makes no system calls: the engine feeds it
/// events and carries out the effects it returns. Times are in milliseconds.
nonisolated public struct Router: Sendable {
    private enum Phase: Equatable {
        case idle
        case focusing(WindowRef, for: KeyboardID)
        /// Waiting for the last replayed key to pass through, so that no new key overtakes it.
        case draining(last: UInt64, deadline: Int)
    }

    private enum Route {
        case deliver
        case drop
        case focus(WindowRef, KeyboardID)
    }

    private static let replayLimit = 100

    private var environment: RouterEnvironment
    private var phase = Phase.idle
    private var held: [Key] = []

    public init(environment: RouterEnvironment) {
        self.environment = environment
    }

    public var nextDeadline: Int? {
        switch phase {
        case .idle, .focusing: nil
        case .draining(_, let deadline): deadline
        }
    }

    public mutating func key(_ key: Key, now: Int) -> (Decision, [Effect]) {
        guard environment.isActive else { return (.pass, []) }
        if phase == .idle {
            switch route(key) {
            case .deliver: return (.pass, [])
            case .drop: return (.discard, [])
            case .focus: break
            }
        }
        held.append(key)
        return (.hold, phase == .idle ? processHeld(now: now) : [])
    }

    public mutating func identified(_ id: UInt64, as source: KeySource, now: Int) -> [Effect] { [] }

    public mutating func focusConfirmed(_ window: WindowRef, now: Int) -> [Effect] {
        guard case .focusing(window, _) = phase else { return [] }
        environment.focused = window
        phase = .idle
        return processHeld(now: now)
    }

    public mutating func overlayResult(isActive: Bool, now: Int) -> [Effect] { [] }

    public mutating func replayObserved(_ id: UInt64, now: Int) -> [Effect] {
        guard case .draining(id, _) = phase else { return [] }
        phase = .idle
        return processHeld(now: now)
    }

    public mutating func update(_ environment: RouterEnvironment, now: Int) -> [Effect] {
        self.environment = environment
        return []
    }

    public mutating func tick(now: Int) -> [Effect] {
        guard case .draining(_, let deadline) = phase, now >= deadline else { return [] }
        phase = .idle
        return processHeld(now: now)
    }

    public mutating func resume(_ keyboard: KeyboardID) {}

    /// Where a key should go, given the window that has focus right now.
    private func route(_ key: Key) -> Route {
        guard key.kind == .down || key.kind == .repeat, !key.isSystemShortcut,
              case .known(let keyboard) = key.source,
              let display = environment.bindings[keyboard],
              case .window(let window) = environment.targets[display],
              window != environment.focused else { return .deliver }
        // A key held on one keyboard must not repeat into the other keyboard's window.
        return key.kind == .repeat ? .drop : .focus(window, keyboard)
    }

    /// Works through the held keys until one of them has to wait.
    private mutating func processHeld(now: Int) -> [Effect] {
        var effects: [Effect] = []
        var ready: [UInt64] = []
        while let key = held.first {
            switch route(key) {
            case .deliver:
                ready.append(key.id)
            case .drop:
                effects.append(.discard([key.id]))
            case .focus(let window, let keyboard):
                // Earlier keys must arrive before focus moves away from them.
                if !ready.isEmpty { return effects + replay(ready, now: now) }
                phase = .focusing(window, for: keyboard)
                return effects + [.focus(window)]
            }
            held.removeFirst()
        }
        return ready.isEmpty ? effects : effects + replay(ready, now: now)
    }

    private mutating func replay(_ ids: [UInt64], now: Int) -> [Effect] {
        guard let last = ids.last else { return [] }
        phase = .draining(last: last, deadline: now + Self.replayLimit)
        return [.replay(ids)]
    }
}
