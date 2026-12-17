import CoreGraphics
import Testing
import TwoKeyboardsCore

private let left = CGRect(x: 0, y: 0, width: 1000, height: 800)
private let right = CGRect(x: 1000, y: 0, width: 1000, height: 800)

private func window(_ token: UInt64, x: CGFloat, visible: Bool = true, ordinary: Bool = true) -> WindowInfo {
    WindowInfo(
        ref: WindowRef(pid: 1, token: token), appName: "App",
        frame: CGRect(x: x, y: 100, width: 400, height: 400), isVisible: visible, isOrdinary: ordinary
    )
}

@Test func lastUsedWindowWins() {
    let windows = [window(1, x: 0), window(2, x: 100)]
    #expect(TargetChooser.target(on: left, lastUsed: windows[1].ref, windowsFrontToBack: windows) == .window(windows[1].ref))
}

@Test func hiddenLastUsedFallsBackToFrontmost() {
    let windows = [window(1, x: 0), window(2, x: 50), window(3, x: 100, visible: false)]
    #expect(TargetChooser.target(on: left, lastUsed: windows[2].ref, windowsFrontToBack: windows) == .window(windows[0].ref))
}

@Test func windowBelongsToDisplayHoldingItsCentre() {
    let straddling = window(1, x: 850)
    #expect(TargetChooser.target(on: right, lastUsed: nil, windowsFrontToBack: [straddling]) == .window(straddling.ref))
    #expect(TargetChooser.target(on: left, lastUsed: nil, windowsFrontToBack: [straddling]) == .noWindow)
}

@Test func movedWindowNoLongerCounts() {
    let moved = window(1, x: 1200)
    let stayed = window(2, x: 0)
    #expect(TargetChooser.target(on: left, lastUsed: moved.ref, windowsFrontToBack: [moved, stayed]) == .window(stayed.ref))
}

@Test func noVisibleWindowMeansNoWindow() {
    let windows = [window(1, x: 0, visible: false), window(2, x: 0, ordinary: false)]
    #expect(TargetChooser.target(on: left, lastUsed: nil, windowsFrontToBack: windows) == .noWindow)
}
