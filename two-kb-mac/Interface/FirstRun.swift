import SwiftUI

/// Explains the two permissions and shows each one turning on as it is granted.
struct FirstRun: View {
    var permissions: Permissions

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Give each keyboard its own display")
                    .font(.title2.weight(.semibold))
                Text("macOS asks you to allow two things first. What you type is never saved or sent anywhere.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 18) {
                PermissionRow(
                    name: "Accessibility", reason: "To bring the right window forward before your key arrives.",
                    isGranted: permissions.accessibility
                ) {
                    Permissions.requestAccessibility()
                    Permissions.openAccessibilitySettings()
                }
                Divider()
                PermissionRow(
                    name: "Input Monitoring", reason: "To tell which keyboard you are typing on.",
                    isGranted: permissions.inputMonitoring
                ) {
                    Permissions.requestInputMonitoring()
                    Permissions.openInputMonitoringSettings()
                }
            }
            Text("Turn on Two Keyboards in each list. If it isn’t there, click + and choose it.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: 440, alignment: .leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
    }
}

private struct PermissionRow: View {
    var name: String
    var reason: String
    var isGranted: Bool
    var allow: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.headline)
                Text(reason)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if isGranted {
                Label("Allowed", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .labelStyle(GrantedLabelStyle())
            } else {
                Button("Allow…", action: allow)
                    .accessibilityLabel("Allow \(name)")
            }
        }
        .frame(minHeight: 40)
    }
}

/// Colours only the tick, so the word keeps full contrast.
private struct GrantedLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon
            configuration.title.foregroundStyle(Color.primary)
        }
    }
}
