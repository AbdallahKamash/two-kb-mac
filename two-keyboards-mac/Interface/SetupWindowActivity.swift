import SwiftUI

/// Brings its window forward when it opens, reports when it starts or stops taking keys,
/// and quietly absorbs the letters pressed there to identify a keyboard. Without this, each one would beep.
struct SetupWindowActivity: NSViewRepresentable {
    var onChange: (Bool) -> Void

    func makeNSView(context: Context) -> ActivityView { ActivityView(onChange: onChange) }
    func updateNSView(_ view: ActivityView, context: Context) { view.onChange = onChange }

    final class ActivityView: NSView {
        var onChange: (Bool) -> Void
        private var observers: [NSObjectProtocol] = []
        private var keyMonitor: Any?

        init(onChange: @escaping (Bool) -> Void) {
            self.onChange = onChange
            super.init(frame: .zero)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used from a nib") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard let window else { return onChange(false) }
            // The app has no Dock icon, so a setup window behind other windows, or on another
            // Space, looks like an app that did not open. Bring it to where the person is.
            window.collectionBehavior.formUnion([.moveToActiveSpace, .fullScreenAuxiliary])
            DispatchQueue.main.async { [weak window] in
                guard let window, window.isVisible else { return }
                NSApp.activate()
                window.makeKeyAndOrderFront(nil)
            }
            let center = NotificationCenter.default
            for (name, isActive) in [
                (NSWindow.didBecomeKeyNotification, true), (NSWindow.didResignKeyNotification, false),
                (NSWindow.willCloseNotification, false),
            ] {
                observers.append(center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.onChange(isActive) }
                })
            }
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak window] event in
                let hasShortcut = !event.modifierFlags.isDisjoint(with: [.command, .control, .option])
                let isText = event.charactersIgnoringModifiers?.unicodeScalars
                    .allSatisfy(CharacterSet.alphanumerics.contains) ?? false
                return event.window === window && isText && !hasShortcut ? nil : event
            }
            onChange(window.isKeyWindow)
        }

        private func stop() {
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
            keyMonitor = nil
        }
    }
}
