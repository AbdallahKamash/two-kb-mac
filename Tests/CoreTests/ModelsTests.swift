import Foundation
import Testing
import TwoKeyboardsCore

private let mac = KeyboardID(vendorID: 0, productID: 0, transport: "FIFO", isBuiltIn: true)
private let razer = KeyboardID(vendorID: 5426, productID: 605, transport: "USB", isBuiltIn: false)
private let a = DisplayID(uuid: "A")
private let b = DisplayID(uuid: "B")

private func binding(_ keyboard: KeyboardID, _ display: DisplayID) -> KeyboardBinding {
    KeyboardBinding(keyboard: keyboard, keyboardName: "keyboard", display: display, displayName: "display")
}

@Test func settingAgainReplacesTheKeyboardsDisplay() {
    var bindings = Bindings()
    bindings.set(binding(mac, a))
    bindings.set(binding(mac, b))
    #expect(bindings.all.count == 1)
    #expect(bindings.display(for: mac) == b)
}

@Test func twoKeyboardsMayShareADisplay() {
    var bindings = Bindings()
    bindings.set(binding(mac, a))
    bindings.set(binding(razer, a))
    #expect(bindings.display(for: mac) == a)
    #expect(bindings.display(for: razer) == a)
}

@Test func removingUnbindsOnlyThatKeyboard() {
    var bindings = Bindings()
    bindings.set(binding(mac, a))
    bindings.set(binding(razer, b))
    bindings.remove(mac)
    #expect(bindings.display(for: mac) == nil)
    #expect(bindings.display(for: razer) == b)
}

@Test func bindingsSurviveEncoding() throws {
    var original = Bindings()
    original.set(binding(mac, a))
    original.set(binding(razer, b))
    let decoded = try JSONDecoder().decode(Bindings.self, from: JSONEncoder().encode(original))
    #expect(decoded == original)
}

// MARK: Matching saved bindings to connected keyboards

private func twin(_ location: Int?) -> KeyboardID {
    KeyboardID(vendorID: 1, productID: 1, transport: "USB", isBuiltIn: false, locationID: location)
}

private func saved(_ pairs: [(KeyboardID, DisplayID)]) -> Bindings {
    var bindings = Bindings()
    for (keyboard, display) in pairs { bindings.set(binding(keyboard, display)) }
    return bindings
}

@Test func twinsKeepTheirOwnBindings() {
    let matched = saved([(twin(1), a), (twin(2), b)]).matched(to: [twin(1), twin(2)])
    #expect(matched.mapValues(\.display) == [twin(1): a, twin(2): b])
}

@Test func remainingTwinKeepsItsBinding() {
    let matched = saved([(twin(1), a), (twin(2), b)]).matched(to: [twin(2)])
    #expect(matched.mapValues(\.display) == [twin(2): b])
}

@Test func newTwinDoesNotTakeAnExistingBinding() {
    let matched = saved([(twin(1), a)]).matched(to: [twin(1), twin(2)])
    #expect(matched.mapValues(\.display) == [twin(1): a])
}

@Test func singleKeyboardKeepsItsBindingInAnotherPort() {
    #expect(saved([(twin(1), a)]).matched(to: [twin(5)]).mapValues(\.display) == [twin(5): a])
}

@Test func bindingSavedWithoutALocationStillMatches() {
    #expect(saved([(twin(nil), a)]).matched(to: [twin(5)]).mapValues(\.display) == [twin(5): a])
}

@Test func twoTwinsInNewPortsAreNotGuessed() {
    #expect(saved([(twin(1), a), (twin(2), b)]).matched(to: [twin(5)]).isEmpty)
}
