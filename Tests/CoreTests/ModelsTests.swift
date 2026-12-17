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
