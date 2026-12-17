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

// MARK: Failures and uncertainty

/// Types one key on the Razer at `start` and lets both attempts to focus time out.
private func failSwitch(_ router: inout Router, id: UInt64, at start: Int) -> [Effect] {
    _ = router.key(key(id, .known(razer)), now: start)
    _ = router.tick(now: start + 600)
    return router.tick(now: start + 1200)
}

@Test func retriesOnceThenDropsAndWarns() {
    var router = Router(environment: environment())
    _ = router.key(key(1, .known(razer)), now: 0)
    #expect(router.nextDeadline == 600)
    #expect(router.tick(now: 599) == [])
    #expect(router.tick(now: 600) == [.focus(wB)])
    #expect(router.tick(now: 1200) == [.discard([1]), .beep, .problem(.switchFailed(razer))])
}

@Test func nextKeyTriesAgainAfterFailure() {
    var router = Router(environment: environment())
    _ = failSwitch(&router, id: 1, at: 0)
    expect(router.key(key(2, .known(razer)), now: 2000), .hold, [.focus(wB)])
}

@Test func threeFailuresPauseTheBinding() {
    var router = Router(environment: environment())
    _ = failSwitch(&router, id: 1, at: 0)
    _ = failSwitch(&router, id: 2, at: 2000)
    #expect(failSwitch(&router, id: 3, at: 4000) == [
        .discard([3]), .beep, .problem(.switchFailed(razer)), .problem(.bindingPaused(razer)),
    ])
    expect(router.key(key(4, .known(razer)), now: 6000), .pass)
}

@Test func successResetsFailureCount() {
    var router = Router(environment: environment())
    _ = failSwitch(&router, id: 1, at: 0)
    _ = failSwitch(&router, id: 2, at: 2000)
    _ = router.key(key(3, .known(razer)), now: 4000)
    _ = router.focusConfirmed(wB, now: 4050)
    _ = router.replayObserved(3, now: 4051)
    _ = router.update(environment(), now: 4100)
    _ = failSwitch(&router, id: 4, at: 5000)
    expect(router.key(key(5, .known(razer)), now: 7000), .hold, [.focus(wB)])
}

@Test func resumeRestoresAPausedBinding() {
    var router = Router(environment: environment())
    for (id, start) in [(1, 0), (2, 2000), (3, 4000)] as [(UInt64, Int)] {
        _ = failSwitch(&router, id: id, at: start)
    }
    router.resume(razer)
    expect(router.key(key(4, .known(razer)), now: 6000), .hold, [.focus(wB)])
}

@Test func failureKeepsTheOtherKeyboardsKeys() {
    var router = Router(environment: environment())
    _ = router.key(key(1, .known(razer)), now: 0)
    _ = router.key(key(2, .known(mac)), now: 5)
    _ = router.tick(now: 600)
    #expect(router.tick(now: 1200) == [
        .discard([1]), .beep, .problem(.switchFailed(razer)), .replay([2]),
    ])
}

@Test func failureStillDeliversModifierChanges() {
    var router = Router(environment: environment())
    _ = router.key(key(1, .known(razer)), now: 0)
    _ = router.key(key(2, .known(razer), .modifiers), now: 5)
    _ = router.tick(now: 600)
    #expect(router.tick(now: 1200) == [
        .discard([1]), .beep, .problem(.switchFailed(razer)), .replay([2]),
    ])
}

@Test func noWindowDropsAndBeeps() {
    var empty = environment()
    empty.targets[b] = .noWindow
    var router = Router(environment: empty)
    expect(router.key(key(1, .known(razer)), now: 0), .hold, [.checkOverlay])
    #expect(router.overlayResult(isActive: false, now: 5) == [
        .discard([1]), .beep, .problem(.noWindow(b)),
    ])
}

@Test func unansweredOverlayCheckCountsAsNoOverlay() {
    var empty = environment()
    empty.targets[b] = .noWindow
    var router = Router(environment: empty)
    _ = router.key(key(1, .known(razer)), now: 0)
    #expect(router.tick(now: 600) == [.discard([1]), .beep, .problem(.noWindow(b))])
}

@Test func overlayReceivesHeldKeys() {
    var router = Router(environment: environment())
    _ = router.key(key(1, .known(razer)), now: 0)
    #expect(router.overlayResult(isActive: true, now: 5) == [.replay([1])])
}

@Test func overlayReceivesKeysWhenDisplayHasNoWindow() {
    var empty = environment()
    empty.targets[b] = .noWindow
    var router = Router(environment: empty)
    _ = router.key(key(1, .known(razer)), now: 0)
    #expect(router.overlayResult(isActive: true, now: 5) == [.replay([1])])
}

@Test func unidentifiedKeyWaitsThenPasses() {
    var router = Router(environment: environment())
    expect(router.key(key(1, .awaiting), now: 0), .hold)
    #expect(router.nextDeadline == 20)
    #expect(router.tick(now: 20) == [.replay([1])])
}

@Test func lateIdentificationRoutes() {
    var router = Router(environment: environment())
    _ = router.key(key(1, .awaiting), now: 0)
    #expect(router.identified(1, as: .known(razer), now: 10) == [.focus(wB)])
}

@Test func unidentifiedKeyJoinsHeldKeys() {
    var router = Router(environment: environment())
    _ = router.key(key(1, .known(razer)), now: 0)
    expect(router.key(key(2, .unknown), now: 5), .hold)
    #expect(router.focusConfirmed(wB, now: 50) == [.replay([1, 2])])
}

@Test func pausingDropsHeldKeys() {
    var router = Router(environment: environment())
    _ = router.key(key(1, .known(razer)), now: 0)
    var off = environment()
    off.isActive = false
    #expect(router.update(off, now: 10) == [.discard([1])])
    #expect(router.nextDeadline == nil)
    expect(router.key(key(2, .known(razer)), now: 20), .pass)
}

@Test func targetDisappearingMidSwitch() {
    var router = Router(environment: environment())
    _ = router.key(key(1, .known(razer)), now: 0)
    let next = WindowRef(pid: 3, token: 3)
    var changed = environment()
    changed.targets[b] = .window(next)
    #expect(router.update(changed, now: 300) == [.focus(next)])
    #expect(router.nextDeadline == 900)
}

@Test func unrelatedUpdateMidSwitchDoesNotRestartIt() {
    var router = Router(environment: environment())
    _ = router.key(key(1, .known(razer)), now: 0)
    #expect(router.update(environment(), now: 300) == [])
    #expect(router.nextDeadline == 600)
}

@Test func lateConfirmationOfAnOldTargetIsIgnored() {
    var router = Router(environment: environment())
    _ = router.key(key(1, .known(razer)), now: 0)
    var changed = environment()
    changed.targets[b] = .window(WindowRef(pid: 3, token: 3))
    _ = router.update(changed, now: 10)
    #expect(router.focusConfirmed(wB, now: 20) == [])
}

// MARK: Out-of-date focus

@Test func focusReadBeforeASwitchCannotUndoIt() {
    var router = Router(environment: environment())
    _ = router.key(key(1, .known(razer)), now: 100)
    _ = router.focusConfirmed(wB, now: 150)
    _ = router.replayObserved(1, now: 151)
    var old = environment()
    old.focusReadAt = 140
    _ = router.update(old, now: 160)
    expect(router.key(key(2, .known(mac)), now: 170), .hold, [.focus(wA)])
}

@Test func focusReadBeforeASwitchDoesNotReplayEarly() {
    var router = Router(environment: environment())
    _ = router.key(key(1, .known(razer)), now: 100)
    var old = environment()
    old.focused = wB
    old.focusReadAt = 90
    #expect(router.update(old, now: 110) == [])
}

@Test func focusReadAfterASwitchIsBelieved() {
    var router = Router(environment: environment())
    _ = router.key(key(1, .known(razer)), now: 100)
    _ = router.focusConfirmed(wB, now: 150)
    _ = router.replayObserved(1, now: 151)
    var fresh = environment()
    fresh.focusReadAt = 200
    _ = router.update(fresh, now: 201)
    expect(router.key(key(2, .known(mac)), now: 210), .pass)
}
