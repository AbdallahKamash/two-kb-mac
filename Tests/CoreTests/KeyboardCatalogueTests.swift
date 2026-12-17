import Testing
import TwoKeyboardsCore

private func raw(
    _ registryID: UInt64, _ name: String, vendor: Int = 5426, product: Int = 605, location: Int = 1,
    builtIn: Bool = false, virtual: Bool = false, pointer: Bool = false, grabbed: Bool = false, used: Bool = false
) -> RawKeyboard {
    RawKeyboard(
        registryID: registryID, name: name, vendorID: vendor, productID: product, transport: "USB",
        locationID: location, isBuiltIn: builtIn, isKarabinerVirtual: virtual, isPointer: pointer,
        isGrabbed: grabbed, wasUsed: used
    )
}

private let macBook = raw(10, "Apple Internal Keyboard / Trackpad", vendor: 0, product: 0, location: 226, builtIn: true)
private let virtual = raw(20, "Karabiner DriverKit VirtualHIDKeyboard 1.8.0", vendor: 1452, product: 591, location: 0, virtual: true)

@Test func oneKeyboardWithSeveralInterfacesAppearsOnce() {
    let catalogue = KeyboardCatalogue([raw(1, "Razer Ornata V2"), raw(2, "Razer Ornata V2")])
    #expect(catalogue.keyboards.map(\.registryIDs) == [[1, 2]])
    #expect(catalogue.keyboard(registryID: 2)?.name == "Razer Ornata V2")
}

@Test func identicalKeyboardsAreSeparatedByLocation() {
    let catalogue = KeyboardCatalogue([raw(1, "Razer", location: 1), raw(2, "Razer", location: 2)])
    #expect(catalogue.keyboards.map(\.id.locationID) == [1, 2])
}

@Test func unpluggingATwinDoesNotChangeTheOthersIdentity() {
    let both = KeyboardCatalogue([raw(1, "Razer", location: 1), raw(2, "Razer", location: 2)])
    let one = KeyboardCatalogue([raw(2, "Razer", location: 2)])
    #expect(one.keyboards[0].id == both.keyboards[1].id)
}

@Test func pointerWithKeyboardInterfaceIsHidden() {
    #expect(KeyboardCatalogue([raw(1, "BT5.2 Mouse", pointer: true)]).keyboards.isEmpty)
}

@Test func keyboardWithTrackpadAppearsOnceUsed() {
    #expect(KeyboardCatalogue([raw(1, "Combo", pointer: true, used: true)]).keyboards.count == 1)
}

@Test func builtInKeyboardComesFirstWithAPlainName() {
    let catalogue = KeyboardCatalogue([raw(1, "Razer Ornata V2"), macBook])
    #expect(catalogue.keyboards.map(\.name) == ["MacBook keyboard", "Razer Ornata V2"])
}

@Test func grabbedKeyboardIsShownThroughKarabiner() {
    let catalogue = KeyboardCatalogue([macBook, raw(1, "Razer Ornata V2", grabbed: true), virtual])
    #expect(catalogue.keyboards.map(\.name) == ["MacBook keyboard", "Razer Ornata V2 (via Karabiner)"])
    #expect(catalogue.keyboard(registryID: 20)?.name == "Razer Ornata V2 (via Karabiner)")
    #expect(catalogue.keyboard(registryID: 1) == nil)
    #expect(catalogue.karabinerConflict.isEmpty)
}

@Test func virtualKeyboardAloneIsHidden() {
    #expect(KeyboardCatalogue([macBook, virtual]).keyboards.map(\.name) == ["MacBook keyboard"])
}

@Test func twoGrabbedKeyboardsConflict() {
    var grabbedMacBook = macBook
    grabbedMacBook.isGrabbed = true
    let catalogue = KeyboardCatalogue([grabbedMacBook, raw(1, "Razer Ornata V2", grabbed: true), virtual])
    #expect(catalogue.karabinerConflict == ["MacBook keyboard", "Razer Ornata V2"])
    #expect(catalogue.keyboards.isEmpty)
}
