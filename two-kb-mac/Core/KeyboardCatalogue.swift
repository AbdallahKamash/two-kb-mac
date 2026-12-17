/// A keyboard interface as the system reports it.
nonisolated public struct RawKeyboard: Equatable, Sendable {
    public var registryID: UInt64
    public var name: String
    public var vendorID: Int
    public var productID: Int
    public var transport: String
    public var locationID: Int
    public var isBuiltIn: Bool
    public var isKarabinerVirtual: Bool
    /// Also reports itself as a mouse or trackpad.
    public var isPointer: Bool
    /// Another app, in practice Karabiner, has exclusive use of it.
    public var isGrabbed: Bool
    public var wasUsed: Bool

    public init(
        registryID: UInt64, name: String, vendorID: Int, productID: Int, transport: String, locationID: Int,
        isBuiltIn: Bool, isKarabinerVirtual: Bool, isPointer: Bool, isGrabbed: Bool, wasUsed: Bool
    ) {
        self.registryID = registryID
        self.name = name
        self.vendorID = vendorID
        self.productID = productID
        self.transport = transport
        self.locationID = locationID
        self.isBuiltIn = isBuiltIn
        self.isKarabinerVirtual = isKarabinerVirtual
        self.isPointer = isPointer
        self.isGrabbed = isGrabbed
        self.wasUsed = wasUsed
    }
}

nonisolated public struct Keyboard: Equatable, Sendable {
    public var id: KeyboardID
    public var name: String
    public var registryIDs: Set<UInt64>
}

/// The keyboards a person can bind right now.
nonisolated public struct KeyboardCatalogue: Equatable, Sendable {
    public private(set) var keyboards: [Keyboard] = []
    /// Keyboards that Karabiner merges into one. Empty unless there are at least two.
    public private(set) var karabinerConflict: [String] = []

    fileprivate struct Model: Hashable {
        var vendorID: Int
        var productID: Int
        var transport: String
    }

    private struct Device: Hashable {
        var model: Model
        var locationID: Int
    }

    public init(_ raw: [RawKeyboard]) {
        let physical = raw.filter { !$0.isKarabinerVirtual && ($0.isBuiltIn || !$0.isPointer || $0.wasUsed) }
        // One keyboard often has several interfaces, so group them by device.
        let devices = Dictionary(grouping: physical) { Device(model: $0.model, locationID: $0.locationID) }
        let locationsPerModel = Dictionary(grouping: devices.keys, by: \.model).mapValues(\.count)
        let ordered = devices.sorted { left, right in
            let (a, b) = (left.value[0], right.value[0])
            if a.isBuiltIn != b.isBuiltIn { return a.isBuiltIn }
            return (a.name, a.locationID) < (b.name, b.locationID)
        }

        var grabbed: [String] = []
        for (device, interfaces) in ordered {
            let first = interfaces[0]
            let name = first.isBuiltIn ? "MacBook keyboard" : first.name
            if interfaces.contains(where: \.isGrabbed) {
                grabbed.append(name)
                continue
            }
            let isDuplicate = locationsPerModel[device.model, default: 0] > 1
            keyboards.append(Keyboard(
                id: first.id(locationID: isDuplicate ? device.locationID : nil),
                name: name,
                registryIDs: Set(interfaces.map(\.registryID))
            ))
        }

        let virtual = raw.filter(\.isKarabinerVirtual)
        if grabbed.count > 1 {
            karabinerConflict = grabbed
        } else if let name = grabbed.first, let first = virtual.first {
            keyboards.append(Keyboard(
                id: first.id(locationID: nil),
                name: "\(name) (via Karabiner)",
                registryIDs: Set(virtual.map(\.registryID))
            ))
        }
    }

    public func keyboard(registryID: UInt64) -> Keyboard? {
        keyboards.first { $0.registryIDs.contains(registryID) }
    }
}

nonisolated private extension RawKeyboard {
    var model: KeyboardCatalogue.Model {
        KeyboardCatalogue.Model(vendorID: vendorID, productID: productID, transport: transport)
    }

    func id(locationID: Int?) -> KeyboardID {
        KeyboardID(
            vendorID: vendorID, productID: productID, transport: transport,
            isBuiltIn: isBuiltIn, locationID: locationID
        )
    }
}
