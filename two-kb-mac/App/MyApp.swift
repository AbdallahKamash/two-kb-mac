import SwiftUI

@main struct MyApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        MenuBarExtra("Two Keyboards", systemImage: model.status == .on ? "keyboard.fill" : "keyboard") {
            ContentView(model: model)
        }
    }
}
