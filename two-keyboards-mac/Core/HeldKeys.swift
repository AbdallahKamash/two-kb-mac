/// The keys that are physically down at this moment, so that a repeat is treated like the press
/// it came from. Kept only in memory, and only until the key is released.
nonisolated public struct HeldKeys: Sendable {
    private struct Press {
        var id: UInt64
        var source: KeySource
        var isDropped = false
    }

    private var presses: [UInt16: Press] = [:]

    public init() {}

    public mutating func pressed(code: UInt16, id: UInt64, source: KeySource) {
        presses[code] = Press(id: id, source: source)
    }

    public mutating func identified(id: UInt64, as source: KeySource) {
        change(id) { $0.source = source }
    }

    /// A press that reached no window must not reach one later by repeating.
    public mutating func dropped(id: UInt64) {
        change(id) { $0.isDropped = true }
    }

    public mutating func released(code: UInt16) {
        presses[code] = nil
    }

    public func source(code: UInt16) -> KeySource {
        guard let source = presses[code]?.source, source != .awaiting else { return .unknown }
        return source
    }

    public func isDropped(code: UInt16) -> Bool {
        presses[code]?.isDropped ?? false
    }

    private mutating func change(_ id: UInt64, _ update: (inout Press) -> Void) {
        guard let code = presses.first(where: { $0.value.id == id })?.key else { return }
        update(&presses[code]!)
    }
}
