#if DEBUG
import SwiftUI

/// Sample states for previews, and for rendering every state to image files with
/// `--render-states <folder>`.
enum StateGallery {
    private static let macBook = KeyboardID(vendorID: 0, productID: 0, transport: "FIFO", isBuiltIn: true)
    private static let razer = KeyboardID(vendorID: 1452, productID: 591, transport: "", isBuiltIn: false)
    private static let builtIn = DisplayID(uuid: "built-in")
    private static let monitor = DisplayID(uuid: "monitor")
    private static let razerName = "Razer Ornata V2 (via Karabiner)"

    private static let laptopScreen = SetupState.DisplayItem(
        id: builtIn, name: "Built-in Retina Display", frame: CGRect(x: 0, y: 124, width: 1470, height: 956), appName: "Notes"
    )
    private static let lg = SetupState.DisplayItem(
        id: monitor, name: "LG FULL HD", frame: CGRect(x: 1470, y: 0, width: 1920, height: 1080), appName: "Safari"
    )

    static var all: [(name: String, state: SetupState)] {
        var bound = SetupState(status: .on)
        bound.displays = [laptopScreen, lg]
        bound.keyboards = [
            .init(id: macBook, name: "MacBook keyboard", display: builtIn),
            .init(id: razer, name: razerName, display: monitor, wasJustUsed: true),
        ]
        func with(_ status: AppStatus, _ change: (inout SetupState) -> Void = { _ in }) -> SetupState {
            var state = bound
            state.status = status
            change(&state)
            return state
        }
        return [
            ("1-permissions", with(.needsPermission) {
                $0.permissions = Permissions(accessibility: true, inputMonitoring: false)
            }),
            ("2-not-set-up", with(.notSetUp) {
                for index in $0.keyboards.indices { $0.keyboards[index].display = nil }
            }),
            ("3-bound", bound),
            ("4-paused", with(.paused) { $0.isOn = false }),
            ("5-disconnected", with(.on) {
                $0.displays = [laptopScreen]
                $0.keyboards.removeLast()
                $0.missingKeyboards = [KeyboardBinding(
                    keyboard: razer, keyboardName: razerName, display: monitor, displayName: "LG FULL HD"
                )]
            }),
            ("6-karabiner", with(.karabinerConflict(["MacBook keyboard", "Razer Ornata V2"])) { $0.keyboards = [] }),
            ("7-secure-input", with(.secureInput)),
            ("8-no-window", with(.problem(.noWindow(monitor))) { $0.displays[1].appName = nil }),
            ("9-switch-failed", with(.problem(.bindingPaused(razer))) { $0.pausedKeyboards = [razer] }),
        ]
    }

    /// Draws each state in a real window, so system controls appear as they ship.
    static func renderIfAsked() {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "--render-states"), arguments.indices.contains(flag + 1) else { return }
        let folder = URL(fileURLWithPath: arguments[flag + 1], isDirectory: true)
        for (name, state) in all {
            for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                let view = NSHostingView(rootView: SetupWindow(state: state, actions: SetupActions())
                    .background(Color(nsColor: .windowBackgroundColor)))
                let window = NSWindow(
                    contentRect: CGRect(x: 0, y: 0, width: 680, height: 380), styleMask: [.titled], backing: .buffered, defer: false
                )
                window.appearance = NSAppearance(named: appearance)
                window.contentView = view
                view.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.15))
                guard let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                view.cacheDisplay(in: view.bounds, to: image)
                try? image.representation(using: .png, properties: [:])?
                    .write(to: folder.appendingPathComponent("\(name)-\(suffix).png"))
            }
        }
        exit(0)
    }
}

#Preview("Bound") { SetupWindow(state: StateGallery.all[2].state, actions: SetupActions()) }
#Preview("Every state") {
    ScrollView {
        ForEach(StateGallery.all, id: \.name) { item in
            SetupWindow(state: item.state, actions: SetupActions())
                .frame(width: 680, height: 460)
                .border(.separator)
        }
    }
    .frame(width: 720, height: 900)
}
#endif
