import Foundation

/// A keyboard, described so it can be recognised again after a relaunch.
nonisolated public struct KeyboardID: Hashable, Codable, Sendable {
    public var vendorID: Int
    public var productID: Int
    public var transport: String
    public var isBuiltIn: Bool
    /// Where it is plugged in, which tells two identical keyboards apart.
    public var locationID: Int?

    public init(vendorID: Int, productID: Int, transport: String, isBuiltIn: Bool, locationID: Int? = nil) {
        self.vendorID = vendorID
        self.productID = productID
        self.transport = transport
        self.isBuiltIn = isBuiltIn
        self.locationID = locationID
    }
}

nonisolated private extension KeyboardID {
    /// The same keyboard, wherever it is plugged in.
    var model: KeyboardID {
        var copy = self
        copy.locationID = nil
        return copy
    }
}

nonisolated public struct DisplayID: Hashable, Codable, Sendable {
    public var uuid: String

    public init(uuid: String) {
        self.uuid = uuid
    }
}

/// A window, valid only while the app that tracks it is running.
nonisolated public struct WindowRef: Hashable, Sendable {
    public var pid: Int32
    public var token: UInt64

    public init(pid: Int32, token: UInt64) {
        self.pid = pid
        self.token = token
    }
}

nonisolated public struct KeyboardBinding: Hashable, Codable, Sendable {
    public var keyboard: KeyboardID
    public var keyboardName: String
    public var display: DisplayID
    public var displayName: String

    public init(keyboard: KeyboardID, keyboardName: String, display: DisplayID, displayName: String) {
        self.keyboard = keyboard
        self.keyboardName = keyboardName
        self.display = display
        self.displayName = displayName
    }
}

/// Every saved binding. A keyboard has at most one display.
nonisolated public struct Bindings: Codable, Equatable, Sendable {
    public private(set) var all: [KeyboardBinding] = []

    public init() {}

    public mutating func set(_ binding: KeyboardBinding) {
        if let index = all.firstIndex(where: { $0.keyboard == binding.keyboard }) {
            all[index] = binding
        } else {
            all.append(binding)
        }
    }

    public mutating func remove(_ keyboard: KeyboardID) {
        all.removeAll { $0.keyboard == keyboard }
    }

    /// The saved binding for each connected keyboard. A keyboard moved to another port keeps
    /// its binding, unless an identical one makes that a guess.
    public func matched(to keyboards: [KeyboardID]) -> [KeyboardID: KeyboardBinding] {
        var matches: [KeyboardID: KeyboardBinding] = [:]
        for keyboard in keyboards {
            matches[keyboard] = all.first { $0.keyboard == keyboard } ?? {
                let sameModel = all.filter { $0.keyboard.model == keyboard.model }
                let isOnlyOne = keyboards.filter { $0.model == keyboard.model }.count == 1
                return isOnlyOne && sameModel.count == 1 ? sameModel[0] : nil
            }()
        }
        return matches
    }

    public func display(for keyboard: KeyboardID) -> DisplayID? {
        all.first { $0.keyboard == keyboard }?.display
    }
}
