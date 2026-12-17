import CoreGraphics
import Foundation
import IOKit.hid

/// Finds the connected keyboards and works out which one produced an event.
/// Everything here runs on the engine's thread.
nonisolated final class KeyboardMonitor: @unchecked Sendable {
    var onChange: ((KeyboardCatalogue) -> Void)?
    var onLateSource: ((UInt64, KeySource) -> Void)?

    private(set) var catalogue = KeyboardCatalogue([])

    /// CGEvent's undocumented field for the registry ID of the sending service.
    private static let senderField = CGEventField(rawValue: 87)
    private static let memory: UInt64 = 250_000_000

    private var manager: IOHIDManager?
    private var raw: [RawKeyboard] = []
    private var usedIDs: Set<UInt64> = []
    private var senderCache: [UInt64: UInt64?] = [:]
    private var recentKeyDowns: [(registryID: UInt64, at: UInt64)] = []
    private var waitingKeys: [(id: UInt64, at: UInt64)] = []

    func start(on runLoop: CFRunLoop) {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(manager, [
            kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop,
            kIOHIDDeviceUsageKey: kHIDUsage_GD_Keyboard,
        ] as CFDictionary)
        let context = Unmanaged.passUnretained(self).toOpaque()
        let changed: IOHIDDeviceCallback = { context, _, _, _ in
            Unmanaged<KeyboardMonitor>.fromOpaque(context!).takeUnretainedValue().refresh()
        }
        IOHIDManagerRegisterDeviceMatchingCallback(manager, changed, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, changed, context)
        IOHIDManagerRegisterInputValueCallback(manager, { context, _, _, value in
            Unmanaged<KeyboardMonitor>.fromOpaque(context!).takeUnretainedValue().received(value)
        }, context)
        IOHIDManagerScheduleWithRunLoop(manager, runLoop, CFRunLoopMode.commonModes.rawValue)
        // Reports exclusive access when Karabiner holds a keyboard. The others still work.
        _ = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        self.manager = manager
        refresh()
    }

    func stop(on runLoop: CFRunLoop) {
        guard let manager else { return }
        IOHIDManagerUnscheduleFromRunLoop(manager, runLoop, CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        self.manager = nil
    }

    /// Reads the keyboards again. Also called on a timer, because Karabiner can take or
    /// release a keyboard without it being reconnected.
    func refresh() {
        guard let manager else { return }
        let devices = (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>) ?? []
        let hasKarabiner = devices.contains { Self.isKarabinerVirtual($0) }
        let found = devices.map { describe($0, checkGrab: hasKarabiner) }.sorted { $0.registryID < $1.registryID }
        guard found != raw else { return }
        let grabChanged = Set(found.filter(\.isGrabbed).map(\.registryID)) != Set(raw.filter(\.isGrabbed).map(\.registryID))
        raw = found
        senderCache = [:]
        if grabChanged {
            IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
            _ = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        let updated = KeyboardCatalogue(found)
        guard updated != catalogue else { return }
        catalogue = updated
        onChange?(updated)
    }

    // MARK: Identifying events

    func source(of event: CGEvent, keyID: UInt64, isKeyDown: Bool) -> KeySource {
        let now = DispatchTime.now().uptimeNanoseconds
        recentKeyDowns.removeAll { now - $0.at > Self.memory }
        let recent = isKeyDown && !recentKeyDowns.isEmpty ? recentKeyDowns.removeFirst().registryID : nil

        if let device = sendingDevice(of: event) ?? recent {
            return source(registryID: device)
        }
        guard isKeyDown else { return .unknown }
        waitingKeys.append((keyID, now))
        return .awaiting
    }

    private func source(registryID: UInt64) -> KeySource {
        if usedIDs.insert(registryID).inserted { refresh() }
        guard let keyboard = catalogue.keyboard(registryID: registryID) else { return .unknown }
        return .known(keyboard.id)
    }

    /// The event names a service that sits below its keyboard in the IORegistry.
    private func sendingDevice(of event: CGEvent) -> UInt64? {
        guard let field = Self.senderField else { return nil }
        let sender = UInt64(bitPattern: event.getIntegerValueField(field))
        guard sender != 0 else { return nil }
        if let cached = senderCache[sender] { return cached }
        let known = Set(raw.map(\.registryID))
        var entry = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(sender))
        var device: UInt64?
        while entry != 0, device == nil {
            var id: UInt64 = 0
            if IORegistryEntryGetRegistryEntryID(entry, &id) == KERN_SUCCESS, known.contains(id) { device = id }
            var parent: io_registry_entry_t = 0
            let result = IORegistryEntryGetParentEntry(entry, kIOServicePlane, &parent)
            IOObjectRelease(entry)
            entry = result == KERN_SUCCESS ? parent : 0
        }
        if entry != 0 { IOObjectRelease(entry) }
        senderCache[sender] = device
        return device
    }

    private func received(_ value: IOHIDValue) {
        let element = IOHIDValueGetElement(value)
        guard IOHIDElementGetUsagePage(element) == UInt32(kHIDPage_KeyboardOrKeypad),
              (4...0xDF).contains(IOHIDElementGetUsage(element)),
              // Caps Lock arrives as a modifier change, so no key-down would ever claim it.
              IOHIDElementGetUsage(element) != UInt32(kHIDUsage_KeyboardCapsLock),
              IOHIDValueGetIntegerValue(value) == 1,
              let registryID = Self.registryID(of: IOHIDElementGetDevice(element)) else { return }
        let now = DispatchTime.now().uptimeNanoseconds
        waitingKeys.removeAll { now - $0.at > Self.memory }
        if waitingKeys.isEmpty {
            recentKeyDowns.append((registryID, now))
        } else {
            onLateSource?(waitingKeys.removeFirst().id, source(registryID: registryID))
        }
    }

    // MARK: Describing devices

    private func describe(_ device: IOHIDDevice, checkGrab: Bool) -> RawKeyboard {
        func number(_ key: String) -> Int { IOHIDDeviceGetProperty(device, key as CFString) as? Int ?? 0 }
        let registryID = Self.registryID(of: device) ?? 0
        let isVirtual = Self.isKarabinerVirtual(device)
        return RawKeyboard(
            registryID: registryID,
            name: Self.name(of: device),
            vendorID: number(kIOHIDVendorIDKey),
            productID: number(kIOHIDProductIDKey),
            transport: IOHIDDeviceGetProperty(device, kIOHIDTransportKey as CFString) as? String ?? "",
            locationID: number(kIOHIDLocationIDKey),
            isBuiltIn: IOHIDDeviceGetProperty(device, kIOHIDBuiltInKey as CFString) as? Bool ?? false,
            isKarabinerVirtual: isVirtual,
            isPointer: IOHIDDeviceConformsTo(device, UInt32(kHIDPage_GenericDesktop), UInt32(kHIDUsage_GD_Mouse)),
            isGrabbed: checkGrab && !isVirtual && Self.isGrabbed(device),
            wasUsed: usedIDs.contains(registryID)
        )
    }

    private static func name(of device: IOHIDDevice) -> String {
        IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String ?? "Keyboard"
    }

    private static func isKarabinerVirtual(_ device: IOHIDDevice) -> Bool {
        name(of: device).hasPrefix("Karabiner") && name(of: device).contains("VirtualHIDKeyboard")
    }

    private static func registryID(of device: IOHIDDevice) -> UInt64? {
        var id: UInt64 = 0
        return IORegistryEntryGetRegistryEntryID(IOHIDDeviceGetService(device), &id) == KERN_SUCCESS ? id : nil
    }

    /// Uses a separate handle, since the manager's own one may already be open.
    private static func isGrabbed(_ device: IOHIDDevice) -> Bool {
        guard let probe = IOHIDDeviceCreate(kCFAllocatorDefault, IOHIDDeviceGetService(device)) else { return false }
        let result = IOHIDDeviceOpen(probe, IOOptionBits(kIOHIDOptionsTypeNone))
        if result == kIOReturnSuccess { IOHIDDeviceClose(probe, IOOptionBits(kIOHIDOptionsTypeNone)) }
        return result == kIOReturnExclusiveAccess
    }
}
