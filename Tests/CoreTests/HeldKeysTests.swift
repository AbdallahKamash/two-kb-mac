import Testing
import TwoKeyboardsCore

private let mac = KeyboardID(vendorID: 0, productID: 0, transport: "FIFO", isBuiltIn: true)

@Test func repeatRemembersWhichKeyboardPressedIt() {
    var held = HeldKeys()
    held.pressed(code: 0, id: 1, source: .known(mac))
    #expect(held.source(code: 0) == .known(mac))
    held.released(code: 0)
    #expect(held.source(code: 0) == .unknown)
}

@Test func lateIdentificationIsRemembered() {
    var held = HeldKeys()
    held.pressed(code: 0, id: 1, source: .awaiting)
    #expect(held.source(code: 0) == .unknown)
    held.identified(id: 1, as: .known(mac))
    #expect(held.source(code: 0) == .known(mac))
}

@Test func droppedPressSilencesItsRepeatsUntilReleased() {
    var held = HeldKeys()
    held.pressed(code: 0, id: 1, source: .known(mac))
    held.dropped(id: 1)
    #expect(held.isDropped(code: 0))
    held.released(code: 0)
    held.pressed(code: 0, id: 2, source: .known(mac))
    #expect(!held.isDropped(code: 0))
}
