import ApplicationServices

/// Connects an Accessibility window to its window-server ID. Private, but long stable
/// and the only exact way to match the two.
@_silgen_name("_AXUIElementGetWindow")
nonisolated private func AXUIElementGetWindowID(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

/// Small helpers over the Accessibility API. Calls can block, so keep them off the main
/// thread and out of the event tap.
nonisolated enum AX {
    static let timeout: Float = 0.1

    static func app(_ pid: pid_t) -> AXUIElement {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, timeout)
        return element
    }

    static func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success ? value : nil
    }

    static func element(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        guard let found = value(element, attribute), CFGetTypeID(found) == AXUIElementGetTypeID() else { return nil }
        return unsafeDowncast(found, to: AXUIElement.self)
    }

    static func role(_ element: AXUIElement) -> String? {
        value(element, kAXRoleAttribute) as? String
    }

    /// Nil when the app does not answer, which is not the same as "no".
    static func isFrontmost(_ app: AXUIElement) -> Bool? {
        value(app, kAXFrontmostAttribute) as? Bool
    }

    static func windowID(_ window: AXUIElement) -> UInt64? {
        var id: CGWindowID = 0
        return AXUIElementGetWindowID(window, &id) == .success && id != 0 ? UInt64(id) : nil
    }

    /// The window an app would type into. A sheet counts as the window it is attached to.
    static func focusedWindow(of app: AXUIElement) -> UInt64? {
        guard let window = element(app, kAXFocusedWindowAttribute) else { return nil }
        if role(window) == kAXSheetRole, let parent = element(window, kAXParentAttribute) { return windowID(parent) }
        return windowID(window)
    }

    static func window(_ id: UInt64, of app: AXUIElement) -> AXUIElement? {
        (value(app, kAXWindowsAttribute) as? [AXUIElement])?.first { windowID($0) == id }
    }
}
