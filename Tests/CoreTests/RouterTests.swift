import Testing
import TwoKeyboardsCore

private let mac = KeyboardID(vendorID: 0, productID: 0, transport: "FIFO", isBuiltIn: true)
private let razer = KeyboardID(vendorID: 5426, productID: 605, transport: "USB", isBuiltIn: false)
private let stranger = KeyboardID(vendorID: 9, productID: 9, transport: "USB", isBuiltIn: false)
private let a = DisplayID(uuid: "A")
private let b = DisplayID(uuid: "B")
private let wA = WindowRef(pid: 1, token: 1)
private let wB = WindowRef(pid: 2, token: 2)

private func environment() -> RouterEnvironment {
    RouterEnvironment(
        isActive: true,
        bindings: [mac: a, razer: b],
        targets: [a: .window(wA), b: .window(wB)],
        focused: wA
    )
}

private func key(_ id: UInt64, _ source: KeySource, _ kind: Key.Kind = .down, shortcut: Bool = false) -> Key {
    Key(id: id, kind: kind, source: source, isSystemShortcut: shortcut)
}

/// Compares a decision and its effects, since tuples are not Equatable.
private func expect(
    _ result: (Decision, [Effect]), _ decision: Decision, _ effects: [Effect] = [],
    sourceLocation: SourceLocation = #_sourceLocation
) {
    #expect(result.0 == decision, sourceLocation: sourceLocation)
    #expect(result.1 == effects, sourceLocation: sourceLocation)
}

// MARK: Normal operation

@Test func focusedWindowPassesThrough() {
    var router = Router(environment: environment())
    expect(router.key(key(1, .known(mac)), now: 0), .pass)
}

@Test func otherKeyboardHoldsAndFocuses() {
    var router = Router(environment: environment())
    expect(router.key(key(1, .known(razer)), now: 0), .hold, [.focus(wB)])
}

@Test func confirmedFocusReplaysInOrder() {
    var router = Router(environment: environment())
    _ = router.key(key(1, .known(razer)), now: 0)
    expect(router.key(key(2, .known(razer), .up), now: 5), .hold)
    expect(router.key(key(3, .known(razer)), now: 10), .hold)
    #expect(router.focusConfirmed(wB, now: 50) == [.replay([1, 2, 3])])
}

@Test func rapidAlternationKeepsOrder() {
    var router = Router(environment: environment())
    _ = router.key(key(1, .known(razer)), now: 0)
    _ = router.key(key(2, .known(mac)), now: 5)
    _ = router.key(key(3, .known(razer)), now: 10)
    #expect(router.focusConfirmed(wB, now: 50) == [.replay([1])])
    #expect(router.replayObserved(1, now: 51) == [.focus(wA)])
    #expect(router.focusConfirmed(wA, now: 100) == [.replay([2])])
    #expect(router.replayObserved(2, now: 101) == [.focus(wB)])
    #expect(router.focusConfirmed(wB, now: 150) == [.replay([3])])
}

@Test func newKeyWaitsForReplay() {
    var router = Router(environment: environment())
    _ = router.key(key(1, .known(razer)), now: 0)
    _ = router.focusConfirmed(wB, now: 50)
    expect(router.key(key(2, .known(razer)), now: 51), .hold)
    #expect(router.replayObserved(1, now: 52) == [.replay([2])])
    #expect(router.replayObserved(2, now: 53) == [])
    expect(router.key(key(3, .known(razer)), now: 54), .pass)
}

@Test func missingReplayReportIsForgiven() {
    var router = Router(environment: environment())
    _ = router.key(key(1, .known(razer)), now: 0)
    _ = router.focusConfirmed(wB, now: 50)
    _ = router.key(key(2, .known(razer)), now: 51)
    #expect(router.nextDeadline == 150)
    #expect(router.tick(now: 149) == [])
    #expect(router.tick(now: 150) == [.replay([2])])
}

@Test func bareModifierNeverSwitches() {
    var router = Router(environment: environment())
    expect(router.key(key(1, .known(razer), .modifiers), now: 0), .pass)
}

@Test func unboundKeyboardPasses() {
    var router = Router(environment: environment())
    expect(router.key(key(1, .known(stranger)), now: 0), .pass)
}

@Test func inactiveRouterPasses() {
    var inactive = environment()
    inactive.isActive = false
    var router = Router(environment: inactive)
    expect(router.key(key(1, .known(razer)), now: 0), .pass)
}

@Test func disconnectedDisplayPasses() {
    var unplugged = environment()
    unplugged.targets[b] = nil
    var router = Router(environment: unplugged)
    expect(router.key(key(1, .known(razer)), now: 0), .pass)
}

@Test func systemShortcutPasses() {
    var router = Router(environment: environment())
    expect(router.key(key(1, .known(razer), shortcut: true), now: 0), .pass)
}

@Test func repeatFromOtherKeyboardIsDropped() {
    var typingOnB = environment()
    typingOnB.focused = wB
    var router = Router(environment: typingOnB)
    expect(router.key(key(1, .known(mac), .repeat), now: 0), .discard)
}

@Test func heldKeyRepeatingDuringASwitchIsDropped() {
    var router = Router(environment: environment())
    _ = router.key(key(1, .known(razer)), now: 0)
    expect(router.key(key(2, .known(mac), .repeat), now: 5), .hold)
    #expect(router.focusConfirmed(wB, now: 50) == [.discard([2]), .replay([1])])
}

@Test func mouseClickDoesNotChangeBinding() {
    var router = Router(environment: environment())
    var clicked = environment()
    clicked.focused = wB
    #expect(router.update(clicked, now: 0) == [])
    expect(router.key(key(1, .known(mac)), now: 1), .hold, [.focus(wA)])
}
