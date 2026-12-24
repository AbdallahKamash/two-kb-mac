import Testing
import TwoKeyboardsCore

private let notes: Int32 = 1
private let spotlight: Int32 = 2
private let menuBar: Int32 = 3
private let windows = [
    ScreenWindow(pid: menuBar, id: 30, layer: 25),
    ScreenWindow(pid: spotlight, id: 20, layer: 23),
    ScreenWindow(pid: notes, id: 10, layer: 0),
]

@Test func floatingWindowWithFocusIsAnOverlay() {
    #expect(Overlay.isActive(windows: windows, frontmost: notes) { $0 == spotlight ? 20 : nil })
}

@Test func floatingWindowsWithoutFocusAreNot() {
    #expect(!Overlay.isActive(windows: windows, frontmost: notes) { _ in nil })
}

@Test func focusInAWindowThatIsNotShowingIsNotAnOverlay() {
    #expect(!Overlay.isActive(windows: windows, frontmost: notes) { $0 == spotlight ? 99 : nil })
}

/// The frontmost app's own panels are ordinary targets, and so are other apps' documents.
@Test func onlyFloatingWindowsOfOtherAppsAreAsked() {
    let panel = ScreenWindow(pid: notes, id: 11, layer: 8)
    let document = ScreenWindow(pid: 4, id: 40, layer: 0)
    #expect(Overlay.candidates(windows: windows + [panel, document], frontmost: notes) == [spotlight, menuBar])
}

/// An alert or floating panel on the other display is where the keys should go, not something in the way.
@Test func theWindowBeingSwitchedToIsNotAnOverlay() {
    let alert = ScreenWindow(pid: 4, id: 40, layer: 8)
    let focused: (Int32) -> UInt64? = { $0 == 4 ? 40 : nil }
    #expect(Overlay.isActive(windows: windows + [alert], frontmost: notes, focusedWindow: focused))
    #expect(!Overlay.isActive(windows: windows + [alert], frontmost: notes, target: 40, focusedWindow: focused))
}

@Test func spotlightStillCountsWhileSwitchingToAnAlert() {
    let alert = ScreenWindow(pid: 4, id: 40, layer: 8)
    #expect(Overlay.isActive(windows: windows + [alert], frontmost: notes, target: 40) {
        [4: 40, spotlight: 20][$0]
    })
}
