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
    /// When `focused` was read, in the router's milliseconds.
    public var focusReadAt: Int

    public init(
        isActive: Bool = false, bindings: [KeyboardID: DisplayID] = [:],
        targets: [DisplayID: DisplayTarget] = [:], focused: WindowRef? = nil, focusReadAt: Int = .max
    ) {
        self.isActive = isActive
        self.bindings = bindings
        self.targets = targets
        self.focused = focused
        self.focusReadAt = focusReadAt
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
        case identifying(UInt64, deadline: Int)
        case focusing(WindowRef, for: KeyboardID, attempt: Int, deadline: Int)
        case checkingOverlay(DisplayID, for: KeyboardID, deadline: Int)
        /// Waiting for the last replayed key to pass through, so that no new key overtakes it.
        case draining(last: UInt64, deadline: Int)
    }

    private enum Route: Equatable {
        case deliver
        case drop
        case identify
        case focus(WindowRef, KeyboardID)
        case noWindow(DisplayID, KeyboardID)
    }

    private static let identifyLimit = 20
    private static let focusLimit = 600
    private static let replayLimit = 100
    private static let maxAttempts = 2
    private static let maxFailures = 3

    private var environment: RouterEnvironment
    private var phase = Phase.idle
    private var held: [Key] = []
    private var failures: [KeyboardID: Int] = [:]
    private var paused: Set<KeyboardID> = []
    /// Focus read before this moment may describe the window we have just left.
    private var lastSwitch = Int.min

    public init(environment: RouterEnvironment) {
        self.environment = environment
    }

    public var nextDeadline: Int? {
        switch phase {
        case .idle: nil
        case .identifying(_, let deadline), .focusing(_, _, _, let deadline),
             .checkingOverlay(_, _, let deadline), .draining(_, let deadline): deadline
        }
    }

    // MARK: Events

    public mutating func key(_ key: Key, now: Int) -> (Decision, [Effect]) {
        guard environment.isActive else { return (.pass, []) }
        if phase == .idle {
            switch route(key) {
            case .deliver: return (.pass, [])
            case .drop: return (.discard, [])
            case .identify, .focus, .noWindow: break
            }
        }
        held.append(key)
        return (.hold, phase == .idle ? processHeld(now: now) : [])
    }

    public mutating func identified(_ id: UInt64, as source: KeySource, now: Int) -> [Effect] {
        guard let index = held.firstIndex(where: { $0.id == id && $0.source == .awaiting }) else { return [] }
        held[index].source = source
        guard case .identifying(id, _) = phase else { return [] }
        return processHeld(now: now)
    }

    public mutating func focusConfirmed(_ window: WindowRef, now: Int) -> [Effect] {
        guard case .focusing(window, let keyboard, _, _) = phase else { return [] }
        environment.focused = window
        lastSwitch = now
        failures[keyboard] = nil
        return processHeld(now: now)
    }

    /// An overlay such as Spotlight or an open menu takes every held key.
    public mutating func overlayResult(isActive: Bool, now: Int) -> [Effect] {
        switch phase {
        case .focusing where isActive, .checkingOverlay where isActive:
            return replay(takeHeld { _ in true }, now: now)
        case .checkingOverlay(let display, let keyboard, _):
            return drop(for: keyboard, because: [.noWindow(display)], now: now)
        default:
            return []
        }
    }

    public mutating func replayObserved(_ id: UInt64, now: Int) -> [Effect] {
        guard case .draining(id, _) = phase else { return [] }
        return processHeld(now: now)
    }

    public mutating func update(_ environment: RouterEnvironment, now: Int) -> [Effect] {
        let knownFocus = self.environment.focused
        self.environment = environment
        if environment.focusReadAt <= lastSwitch { self.environment.focused = knownFocus }
        guard environment.isActive else { return abandonHeld(now: now) }
        guard let first = held.first else { return [] }
        let next = route(first)
        switch phase {
        // A change elsewhere must not restart a switch that is already under way.
        case .focusing(let window, let keyboard, _, _) where next == .focus(window, keyboard): return []
        case .checkingOverlay(let display, let keyboard, _) where next == .noWindow(display, keyboard): return []
        case .focusing, .checkingOverlay: return processHeld(now: now)
        case .idle, .identifying, .draining: return []
        }
    }

    public mutating func tick(now: Int) -> [Effect] {
        guard let nextDeadline, now >= nextDeadline else { return [] }
        switch phase {
        case .idle:
            return []
        case .identifying(let id, _):
            return identified(id, as: .unknown, now: now)
        case .focusing(let window, let keyboard, let attempt, _) where attempt < Self.maxAttempts:
            phase = .focusing(window, for: keyboard, attempt: attempt + 1, deadline: now + Self.focusLimit)
            lastSwitch = now
            return [.focus(window)]
        case .focusing(_, let keyboard, _, _):
            var problems = [Problem.switchFailed(keyboard)]
            failures[keyboard, default: 0] += 1
            if failures[keyboard] == Self.maxFailures {
                failures[keyboard] = nil
                paused.insert(keyboard)
                problems.append(.bindingPaused(keyboard))
            }
            return drop(for: keyboard, because: problems, now: now)
        case .checkingOverlay:
            return overlayResult(isActive: false, now: now)
        case .draining:
            return processHeld(now: now)
        }
    }

    public mutating func resume(_ keyboard: KeyboardID) {
        paused.remove(keyboard)
        failures[keyboard] = nil
    }

    // MARK: Decisions

    /// Where a key should go, given the window that has focus right now.
    private func route(_ key: Key) -> Route {
        guard key.isTyping, !key.isSystemShortcut else { return .deliver }
        if key.source == .awaiting { return .identify }
        guard case .known(let keyboard) = key.source, !paused.contains(keyboard),
              let display = environment.bindings[keyboard],
              let target = environment.targets[display] else { return .deliver }
        if case .window(environment.focused) = target { return .deliver }
        // A key held on one keyboard must not repeat into the other keyboard's window.
        if key.kind == .repeat { return .drop }
        switch target {
        case .window(let window): return .focus(window, keyboard)
        case .noWindow: return .noWindow(display, keyboard)
        }
    }

    /// Works through the held keys until one of them has to wait.
    private mutating func processHeld(now: Int) -> [Effect] {
        phase = .idle
        var effects: [Effect] = []
        var ready: [UInt64] = []
        while let key = held.first {
            let route = route(key)
            switch route {
            case .deliver: ready.append(key.id)
            case .drop: effects.append(.discard([key.id]))
            // Earlier keys must arrive before focus moves away from them.
            case .identify, .focus, .noWindow:
                return effects + (ready.isEmpty ? wait(on: key, route, now: now) : replay(ready, now: now))
            }
            held.removeFirst()
        }
        return effects + replay(ready, now: now)
    }

    private mutating func wait(on key: Key, _ route: Route, now: Int) -> [Effect] {
        switch route {
        case .deliver, .drop:
            return []
        case .identify:
            phase = .identifying(key.id, deadline: now + Self.identifyLimit)
            return []
        case .focus(let window, let keyboard):
            phase = .focusing(window, for: keyboard, attempt: 1, deadline: now + Self.focusLimit)
            lastSwitch = now
            return [.focus(window)]
        case .noWindow(let display, let keyboard):
            phase = .checkingOverlay(display, for: keyboard, deadline: now + Self.focusLimit)
            return [.checkOverlay]
        }
    }

    private mutating func replay(_ ids: [UInt64], now: Int) -> [Effect] {
        guard let last = ids.last else { return [] }
        phase = .draining(last: last, deadline: now + Self.replayLimit)
        return [.replay(ids)]
    }

    /// Drops what `keyboard` typed, up to the other keyboard's first key. Key-ups and modifier
    /// changes stay, so that no app is left believing a key is still down.
    private mutating func drop(for keyboard: KeyboardID, because problems: [Problem], now: Int) -> [Effect] {
        let end = held.firstIndex { key in
            guard key.isTyping, case .known(let other) = key.source else { return false }
            return other != keyboard
        } ?? held.endIndex
        let dropped = held[..<end].filter(\.isTyping).map(\.id)
        held.removeAll { dropped.contains($0.id) }
        return [.discard(dropped), .beep] + problems.map(Effect.problem) + processHeld(now: now)
    }

    private mutating func abandonHeld(now: Int) -> [Effect] {
        let dropped = takeHeld(where: \.isTyping)
        let rest = takeHeld { _ in true }
        phase = .idle
        return (dropped.isEmpty ? [] : [.discard(dropped)]) + (rest.isEmpty ? [] : [.replay(rest)])
    }

    private mutating func takeHeld(where matches: (Key) -> Bool) -> [UInt64] {
        let taken = held.filter(matches).map(\.id)
        held.removeAll(where: matches)
        return taken
    }
}

nonisolated private extension Key {
    var isTyping: Bool { kind == .down || kind == .repeat }
}
