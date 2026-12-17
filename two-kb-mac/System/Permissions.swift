import AppKit
import ApplicationServices
import IOKit.hid

struct Permissions: Equatable {
    var accessibility: Bool
    var inputMonitoring: Bool

    var allGranted: Bool { accessibility && inputMonitoring }

    static func current() -> Permissions {
        Permissions(
            accessibility: AXIsProcessTrusted(),
            inputMonitoring: IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
        )
    }

    /// Shows the system prompt, which also adds the app to the list in System Settings.
    static func requestAccessibility() {
        let prompt = "AXTrustedCheckOptionPrompt"
        _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
    }

    static func requestInputMonitoring() {
        _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
    }

    static func openAccessibilitySettings() { open("Privacy_Accessibility") }
    static func openInputMonitoringSettings() { open("Privacy_ListenEvent") }

    private static func open(_ pane: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") else { return }
        NSWorkspace.shared.open(url)
    }
}
