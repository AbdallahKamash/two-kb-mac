import SwiftUI

@main struct MyApp: App {
    @State private var model: AppModel

    init() {
        #if DEBUG
        StateGallery.renderIfAsked()
        #endif
        _model = State(initialValue: AppModel())
    }

    var body: some Scene {
        MenuBarExtra {
            MenuContent(state: model.setupState, actions: model.setupActions)
        } label: {
            let copy = StatusCopy(model.setupState)
            Image(systemName: copy.symbol)
                .accessibilityLabel("Two Keyboards, \(copy.title)")
        }

        Window("Two Keyboards", id: SetupWindow.id) {
            SetupWindow(state: model.setupState, actions: model.setupActions)
                .background(SetupWindowActivity { model.isSetupWindowActive = $0 })
        }
        .defaultSize(width: 680, height: 380)
        .windowResizability(.contentMinSize)
        // Opens by itself only when there is something to set up.
        .defaultLaunchBehavior(model.status == .needsPermission || model.bindings.all.isEmpty ? .presented : .suppressed)
        .restorationBehavior(.disabled)
    }
}
