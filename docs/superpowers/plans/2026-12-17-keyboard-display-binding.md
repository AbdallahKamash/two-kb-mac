# Two Keyboards Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A macOS menu bar app that sends each keyboard's typing to the window last used on the display it is bound to.

**Architecture:** All decisions live in `Core`, pure Swift with no system calls, tested with `swift test`. Thin adapters feed it key events, devices, displays and focus. An event tap on its own thread holds keys while a separate queue moves focus.

**Tech Stack:** Swift, SwiftUI, AppKit, CoreGraphics event taps, Accessibility API, IOKit HID, Swift Testing. No third-party dependencies.

**Spec:** `docs/superpowers/specs/2026-12-17-keyboard-display-binding-design.md`

## Global Constraints

- macOS only; deployment target stays 27.2.1. App Sandbox off, hardened runtime on.
- Bundle ID `com.abdallahkamash.twokeyboards`; signing team unchanged. Product name `Two Keyboards`, module `TwoKeyboards`.
- Never store, log or transmit key codes or characters, including in debug logs.
- The event tap callback makes no Accessibility calls and never waits.
- Never edit Karabiner's settings.
- Focus confirmation limit 600 ms, two attempts; 3 failures in a row pause a binding; identification wait 20 ms.
- Everything in `Core` is `nonisolated` and `Sendable` (the app target defaults to MainActor).
- Work on branch `feature/two-keyboards`. Leave the already-modified `xcschememanagement.plist` out of commits.

## Review Focus

1. A key held down on one keyboard while the other types: its repeats must not land in the other window. (Task 2)
2. Pausing while keys are held: routing stops at once and held keys are dropped, not typed elsewhere. (Task 3)
3. The target app quits during a switch: the keyboard recovers on the next key. (Task 3)
4. Mirrored displays or a closed lid: the missing display counts as disconnected and typing is normal. (Task 4)
5. Two identical keyboards: each keeps its own binding. (Task 4)

## File Structure

| Path | Responsibility |
|---|---|
| `Package.swift`, `Tests/CoreTests/` | Runs Core tests without an Xcode test target |
| `two-keyboards-mac/Core/Models.swift` | Shared value types |
| `two-keyboards-mac/Core/Router.swift` | Routing state machine |
| `two-keyboards-mac/Core/KeyboardCatalogue.swift` | Raw devices to keyboards; Karabiner conflict |
| `two-keyboards-mac/Core/TargetChooser.swift` | Which window a display's keys go to |
| `two-keyboards-mac/Core/Shortcuts.swift` | Which shortcuts never switch |
| `two-keyboards-mac/Core/AppStatus.swift` | One status for menu, icon and window |
| `two-keyboards-mac/System/BindingStore.swift` | Saves bindings in UserDefaults |
| `two-keyboards-mac/System/KeyboardMonitor.swift` | IOHIDManager; event to keyboard |
| `two-keyboards-mac/System/DisplayMonitor.swift` | Displays and changes |
| `two-keyboards-mac/System/WindowTracker.swift` | Last-used window per display |
| `two-keyboards-mac/System/FocusSwitcher.swift` | Moves and confirms focus; detects overlays |
| `two-keyboards-mac/System/RoutingEngine.swift` | Tap thread; runs the Router |
| `two-keyboards-mac/System/Permissions.swift` | Permission state and requests |
| `two-keyboards-mac/App/AppModel.swift` | Observable state; joins the parts |
| `two-keyboards-mac/App/MyApp.swift`, `two-keyboards-mac/Interface/` | Menu, setup window, first run |

Commands used throughout:

- **TEST:** `swift test`
- **BUILD:** `xcodebuild -project two-keyboards-mac.xcodeproj -scheme two-keyboards-mac -destination 'platform=macOS' -derivedDataPath build build`, expecting `** BUILD SUCCEEDED **`

---

### Task 1: Project setup, shared types and saved bindings

**Files:** Create `Package.swift`, `.gitignore`, `Core/Models.swift`, `System/BindingStore.swift`, `Tests/CoreTests/ModelsTests.swift`. Modify `two-keyboards-mac.xcodeproj/project.xcproj`. Delete the Playgrounds sample from `ContentView.swift`.

**Produces:**

```swift
public struct KeyboardID: Hashable, Codable, Sendable {
    public var vendorID: Int, productID: Int, transport: String, isBuiltIn: Bool
    public var locationID: Int?   // set only to separate identical models
}
public struct DisplayID: Hashable, Codable, Sendable { public var uuid: String }
public struct WindowRef: Hashable, Sendable { public var pid: Int32; public var token: UInt64 }
public struct Binding: Hashable, Codable, Sendable {
    public var keyboard: KeyboardID; public var keyboardName: String
    public var display: DisplayID; public var displayName: String
}
public struct Bindings: Codable, Equatable, Sendable {
    public private(set) var all: [Binding]
    public mutating func set(_ binding: Binding)          // replaces that keyboard's binding
    public mutating func remove(_ keyboard: KeyboardID)
    public func display(for keyboard: KeyboardID) -> DisplayID?
}
// App target
final class BindingStore { init(defaults: UserDefaults = .standard); func load() -> Bindings; func save(_: Bindings) }
```

- [ ] **Step 1:** `git switch -c feature/two-keyboards`; commit the spec and this plan.
- [ ] **Step 2:** In `project.xcproj` set `ENABLE_APP_SANDBOX` `NO`, `SDKROOT` `macosx`, `SUPPORTED_PLATFORMS` `macosx`, `PRODUCT_BUNDLE_IDENTIFIER`, `PRODUCT_NAME` and `PRODUCT_MODULE_NAME` as in Global Constraints, and `INFOPLIST_KEY_LSUIElement` `YES`. Remove `INFOPLIST_KEY_UI*` and `TARGETED_DEVICE_FAMILY`. These edits were tried on a copy and build.
- [ ] **Step 3:** Add `Package.swift` (tools 6.2, macOS 26): target `TwoKeyboardsCore` at `two-keyboards-mac/Core`, test target `CoreTests` at `Tests/CoreTests`. Ignore `.build/` and `build/`.
- [ ] **Step 4:** Write failing tests, then run TEST and see them fail to compile.

```swift
@Test func settingAgainReplacesTheKeyboardsDisplay()  // set(mac→A), set(mac→B): all.count == 1, display(for: mac) == B
@Test func twoKeyboardsMayShareADisplay()             // set(mac→A), set(razer→A): both return A
@Test func bindingsSurviveEncoding()                  // JSON encode then decode == original
```

- [ ] **Step 5:** Implement the types and store. Unreadable saved data loads as empty and is left in place until the next save.
- [ ] **Step 6:** TEST passes; BUILD succeeds; `codesign -d --entitlements - "build/Build/Products/Debug/Two Keyboards.app"` shows no sandbox entitlement. Commit.

---

### Task 2: Router, normal operation

**Files:** Create `Core/Router.swift`, `Tests/CoreTests/RouterTests.swift`.

**Produces:**

```swift
public enum KeySource: Equatable, Sendable { case known(KeyboardID), unknown, awaiting }
public struct Key: Equatable, Sendable {
    public enum Kind: Sendable { case down, `repeat`, up, modifiers }
    public var id: UInt64, kind: Kind, source: KeySource, isSystemShortcut: Bool
}
public enum DisplayTarget: Equatable, Sendable { case window(WindowRef), noWindow }
public struct RouterEnvironment: Equatable, Sendable {
    public var isActive: Bool                        // on, permitted, setup window not focused
    public var bindings: [KeyboardID: DisplayID]     // usable bindings only
    public var targets: [DisplayID: DisplayTarget]   // a disconnected display is absent
    public var focused: WindowRef?
}
public enum Decision: Equatable, Sendable { case pass, hold, discard }
public enum Problem: Equatable, Sendable { case noWindow(DisplayID), switchFailed(KeyboardID), bindingPaused(KeyboardID) }
public enum Effect: Equatable, Sendable {
    case focus(WindowRef), checkOverlay, replay([UInt64]), discard([UInt64]), beep, problem(Problem)
}
public struct Router: Sendable {
    public init(environment: RouterEnvironment)
    public var nextDeadline: Int? { get }            // milliseconds
    public mutating func key(_ key: Key, now: Int) -> (Decision, [Effect])
    public mutating func identified(_ id: UInt64, as source: KeySource, now: Int) -> [Effect]
    public mutating func focusConfirmed(_ window: WindowRef, now: Int) -> [Effect]
    public mutating func overlayResult(isActive: Bool, now: Int) -> [Effect]
    public mutating func replayObserved(_ id: UInt64, now: Int) -> [Effect]
    public mutating func update(_ environment: RouterEnvironment, now: Int) -> [Effect]
    public mutating func tick(now: Int) -> [Effect]
    public mutating func resume(_ keyboard: KeyboardID)
}
```

**How it works.** Held keys form one queue, processed from the front:

- A `down` from a keyboard whose target is not focused emits `.focus` and waits. Every other kind goes with the key before it.
- After a replay, new keys stay held until `replayObserved` reports the last replayed key, or 100 ms pass. This stops a fresh key overtaking a replayed one.
- `focusConfirmed` sets `focused` inside the router without waiting for the next environment update.

- [ ] **Step 1:** Write failing tests. Fixtures: `mac` bound to `A` with target `wA`, `razer` bound to `B` with target `wB`, `wA` focused.

```swift
@Test func focusedWindowPassesThrough()        // mac down → (.pass, [])
@Test func otherKeyboardHoldsAndFocuses()      // razer down 1 → (.hold, [.focus(wB)])
@Test func confirmedFocusReplaysInOrder()      // razer: id 1 down, id 2 up, id 3 down; confirm wB → [.replay([1, 2, 3])]
@Test func rapidAlternationKeepsOrder()        // razer 1, mac 2, razer 3: confirm wB → replay [1], focus wA;
                                               // confirm wA → replay [2], focus wB; confirm wB → replay [3]
@Test func newKeyWaitsForReplay()              // after replay [1], razer 2 → .hold; replayObserved(1) → [.replay([2])]
@Test func missingReplayReportIsForgiven()     // as above, tick(100 ms later) → [.replay([2])]
@Test func bareModifierNeverSwitches()         // razer modifiers → (.pass, [])
@Test func unboundInactiveOrDisconnectedPass() // three cases → (.pass, [])
@Test func systemShortcutPasses()              // razer down, isSystemShortcut → (.pass, [])
@Test func repeatFromOtherKeyboardIsDropped()  // wB focused, mac repeat → (.discard, [])
@Test func mouseClickDoesNotChangeBinding()    // update(focused: wB), mac down → (.hold, [.focus(wA)])
```

- [ ] **Step 2:** TEST fails. Implement. TEST passes. Commit.

---

### Task 3: Router, failures and uncertainty

**Files:** Modify `Core/Router.swift`, `Tests/CoreTests/RouterTests.swift`.

- [ ] **Step 1:** Write failing tests.

```swift
@Test func retriesOnceThenDropsAndWarns()
// razer down at 0; tick(600) → [.focus(wB)]; tick(1200) → [.discard([1]), .beep, .problem(.switchFailed(razer))]
@Test func nextKeyTriesAgainAfterFailure()     // after the above, razer down → (.hold, [.focus(wB)])
@Test func threeFailuresPauseTheBinding()      // third failure also emits .problem(.bindingPaused(razer)); next razer down → (.pass, [])
@Test func successResetsFailureCount()         // fail, fail, succeed, fail → not paused
@Test func resumeRestoresAPausedBinding()      // resume(razer); razer down → .hold
@Test func failureKeepsTheOtherKeyboardsKeys() // razer 1, mac 2; razer fails → discard [1] only, then 2 is handled
@Test func noWindowDropsAndBeeps()             // B is .noWindow: razer down → (.hold, [.checkOverlay]);
                                               // overlayResult(false) → [.discard([1]), .beep, .problem(.noWindow(B))]
@Test func overlayReceivesHeldKeys()           // .focus or .checkOverlay pending; overlayResult(true) → [.replay([1])]
@Test func unidentifiedKeyWaitsThenPasses()    // .awaiting at 0 → .hold; tick(20) → [.replay([1])]
@Test func lateIdentificationRoutes()          // .awaiting, identified as razer at 10 → [.focus(wB)]
@Test func unidentifiedKeyJoinsHeldKeys()      // razer 1, unknown 2; confirm wB → [.replay([1, 2])]
@Test func pausingDropsHeldKeys()              // razer 1 held; update(isActive: false) → [.discard([1])]; next key passes
@Test func targetDisappearingMidSwitch()       // razer 1 held; update(targets[B] = wB2) → [.focus(wB2)] with a fresh 600 ms
```

- [ ] **Step 2:** TEST fails. Implement. TEST passes, including Task 2. Commit.

---

### Task 4: Keyboards, displays and shortcuts

**Files:** Create `Core/KeyboardCatalogue.swift`, `Core/Shortcuts.swift`, `System/KeyboardMonitor.swift`, `System/DisplayMonitor.swift`, and tests for both Core files.

**Produces:**

```swift
public struct RawKeyboard: Equatable, Sendable {
    public var registryID: UInt64, name: String, vendorID: Int, productID: Int, transport: String
    public var locationID: Int, isBuiltIn: Bool, isKarabinerVirtual: Bool, isPointer: Bool, isGrabbed: Bool
}
public struct Keyboard: Equatable, Sendable { public var id: KeyboardID; public var name: String; public var registryIDs: Set<UInt64> }
public struct KeyboardCatalogue: Equatable, Sendable {
    public init(_ raw: [RawKeyboard])
    public var keyboards: [Keyboard]          // ones a person can bind now
    public var karabinerConflict: [String]    // names of grabbed keyboards when there are two or more, else empty
    public func keyboard(registryID: UInt64) -> Keyboard?
}
public struct Shortcut: Hashable, Sendable { public var keyCode: UInt16; public var modifiers: UInt64 }
public struct SystemShortcuts: Sendable { public init(system: Set<Shortcut>); public func contains(_: Shortcut) -> Bool }
// App target
final class KeyboardMonitor { var onChange: (KeyboardCatalogue) -> Void; func source(of: CGEvent, keyID: UInt64) -> KeySource; var onLateSource: (UInt64, KeySource) -> Void }
struct Display: Equatable { var id: DisplayID; var name: String; var frame: CGRect; var isBuiltIn: Bool }
@MainActor final class DisplayMonitor { private(set) var displays: [Display]; var onChange: ([Display]) -> Void }
```

- [ ] **Step 1:** Write failing tests.

```swift
@Test func oneKeyboardWithSeveralInterfacesAppearsOnce()   // two Razer entries, same location → one, both registry IDs
@Test func identicalKeyboardsAreSeparatedByLocation()      // same model, two locations → two IDs with locationID set
@Test func singleKeyboardHasNoLocation()                   // so it can move to another port
@Test func pointerWithKeyboardInterfaceIsHidden()          // the "BT5.2 Mouse" case
@Test func grabbedKeyboardIsShownThroughKarabiner()        // Razer grabbed + virtual → one entry, "Razer Ornata V2 (via Karabiner)", virtual's ID
@Test func virtualKeyboardAloneIsHidden()                 // nothing grabbed (Razer unplugged) → not listed, so its binding shows disconnected
@Test func twoGrabbedKeyboardsConflict()                   // both names in karabinerConflict; virtual not in keyboards
@Test func systemShortcutsNeverSwitch()                    // empty system set still contains Cmd+Tab, Cmd+Shift+Tab, Cmd+Option+Esc
@Test func windowCyclingDoesSwitch()                       // Cmd+` is not contained, even if the system set lists it
```

- [ ] **Step 2:** TEST fails. Implement Core. TEST passes.
- [ ] **Step 3:** Implement `KeyboardMonitor` on IOHIDManager (usage page 1, usage 6).
  - `isGrabbed` means `IOHIDDeviceOpen` returns `kIOReturnExclusiveAccess`. Do not treat that result from the manager as fatal.
  - `source(of:keyID:)` reads event field 87 and walks up the IORegistry to a known registry ID. If it is 0, use an unmatched HID key-down under 250 ms old, otherwise return `.awaiting` and report through `onLateSource`.
- [ ] **Step 4:** Implement `DisplayMonitor` with `CGDisplayCreateUUIDFromDisplayID` and the reconfiguration callback. Leave out sleeping displays and the secondary of a mirrored pair. Load system shortcuts with `CopySymbolicHotKeys`, enabled entries only.
- [ ] **Step 5:** BUILD succeeds. Commit.

---

### Task 5: Windows and focus

**Files:** Create `Core/TargetChooser.swift`, `System/WindowTracker.swift`, `System/FocusSwitcher.swift`, `Tests/CoreTests/TargetChooserTests.swift`.

**Produces:**

```swift
public struct WindowInfo: Equatable, Sendable { public var ref: WindowRef; public var appName: String; public var frame: CGRect; public var isVisible: Bool; public var isOrdinary: Bool }
public enum TargetChooser {
    public static func target(on display: CGRect, lastUsed: WindowRef?, windowsFrontToBack: [WindowInfo]) -> DisplayTarget
}
// App target
@MainActor final class WindowTracker {
    var onChange: (_ targets: [DisplayID: DisplayTarget], _ focused: WindowRef?) -> Void
    func appName(for: WindowRef) -> String?
    func element(for: WindowRef) -> AXUIElement?
}
final class FocusSwitcher {
    enum Result { case confirmed(WindowRef), overlay }
    func focus(_ window: WindowRef, element: AXUIElement, completion: @escaping (Result) -> Void)
    func checkOverlay(completion: @escaping (Bool) -> Void)
}
```

- [ ] **Step 1:** Write failing tests.

```swift
@Test func lastUsedWindowWins()                    // visible and on the display, though not frontmost
@Test func hiddenLastUsedFallsBackToFrontmost()    // isVisible false → first visible ordinary window there
@Test func windowBelongsToDisplayHoldingItsCentre()
@Test func movedWindowNoLongerCounts()             // last used, but its centre is now on the other display
@Test func noVisibleWindowMeansNoWindow()          // → .noWindow; panels with isOrdinary false are ignored
```

- [ ] **Step 2:** TEST fails. Implement. TEST passes.
- [ ] **Step 3:** Implement `WindowTracker` from `NSWorkspace` notifications (activation, launch, quit, Space change) and an `AXObserver` per app (focused, created, destroyed, moved, miniaturised). Use `CGWindowListCopyWindowInfo` for front-to-back order and visibility, and a 1 s refresh as a safety net. Ignore this app's own windows.
- [ ] **Step 4:** Implement `FocusSwitcher` on its own serial queue with a 0.1 s Accessibility timeout.
  - First check for an overlay: the system-wide focused app differs from the frontmost app, or the focused element is a menu. If so, return `.overlay` without moving focus.
  - Otherwise set the window main, raise it, set the app frontmost, and poll every 5 ms until the app is frontmost and the window focused. This is the method the throwaway test proved. A newer request cancels the older one.
- [ ] **Step 5:** BUILD succeeds. Commit.

---

### Task 6: Routing engine and a plain working app

**Files:** Create `System/RoutingEngine.swift`, `System/Permissions.swift`, `App/AppModel.swift`, `Core/AppStatus.swift`, `Tests/CoreTests/AppStatusTests.swift`. Move `MyApp.swift` to `App/`.

**Produces:**

```swift
public enum AppStatus: Equatable, Sendable {
    case needsPermission, paused, karabinerConflict([String]), secureInput
    case problem(Problem), notSetUp, on
    public static func current(permitted: Bool, isOn: Bool, conflict: [String], secureInput: Bool, problem: Problem?, hasBindings: Bool) -> AppStatus
}
final class RoutingEngine {
    func start() -> Bool; func stop()
    func update(_ environment: RouterEnvironment); func resume(_ keyboard: KeyboardID)
    var onKeyboardUsed: (KeyboardID) -> Void; var onProblem: (Problem) -> Void
}
@MainActor @Observable final class AppModel { /* keyboards, displays, bindings, status, isOn, targetAppName(for:), lastUsedKeyboard, bind(_:to:), unbind(_:) */ }
```

- [ ] **Step 1:** Write failing tests: status priority follows the case order above, and a `noWindow` problem clears on the next successful key. TEST fails, implement, TEST passes.
- [ ] **Step 2:** Implement `RoutingEngine` on a dedicated thread with its own run loop.
  - Use an active session tap at the head for key down, key up and flags changed. Convert events to `Key`, run the `Router`, and keep held `CGEvent` copies by ID.
  - Replay with `post(tap: .cgSessionEventTap)`, marked in `eventSourceUserData`. Marked events pass and call `replayObserved`.
  - Set one timer from `nextDeadline`. Re-enable the tap after `tapDisabledByTimeout`, and after wake.
- [ ] **Step 3:** Implement `Permissions` (check, request, poll each second, open the right settings pane). On revocation, stop the engine. Check `IsSecureEventInputEnabled()` each second.
- [ ] **Step 4:** Implement `AppModel` and a plain `MenuBarExtra`: status, On switch, each keyboard with a display picker, Quit. The environment is inactive while the setup window is key. Leave out the virtual keyboard's binding during a Karabiner conflict.
- [ ] **Step 5:** TEST and BUILD pass. Quit the throwaway test app, launch this one, and have the user grant permissions. Both keyboards must route between two apps and between two windows of one app. Quitting and pausing must restore normal typing. Commit.

---

### Task 7: Interface

**Files:** Create `Interface/SetupWindow.swift`, `Interface/DisplayMap.swift`, `Interface/FirstRun.swift`, `Interface/MenuContent.swift`, `PRODUCT.md`. Modify `App/MyApp.swift`. Delete `ContentView.swift`.

- [ ] **Step 1:** Load `impeccable`; complete its setup for a native macOS utility in Operate mode. Write `PRODUCT.md` from the spec.
- [ ] **Step 2:** Build the menu: On/Paused, bindings with live target apps, the current problem and its fix, Set Up Keyboards, Quit. Use three distinct icons: on, paused, needs attention. A paused binding offers Resume.
- [ ] **Step 3:** Build the setup window: displays in their real arrangement, keyboards on them, "Press a key on a keyboard to identify it", assignment by drag or by menu.
- [ ] **Step 4:** Build first run: plain-language reasons for Accessibility and Input Monitoring, live granted state, then straight to setup.
- [ ] **Step 5:** Add previews for all nine spec states, in light and dark. Check VoiceOver labels, full keyboard use, and Reduce Motion.
- [ ] **Step 6:** Look at the rendered window and menu in the running app and fix what shows. TEST and BUILD pass. Commit.

---

### Task 8: Full check with both keyboards

**Files:** Create `docs/verification.md`, `README.md`.

- [ ] **Step 1:** With the user, work through the spec's Verification list and record a result for each line: Notes, TextEdit, Safari, a Chromium browser, Xcode, Terminal; two windows of one app; full screen; Cmd+C, Cmd+Tab, Spotlight and a launcher; a password field; unplugging each device; sleep and wake; revoking a permission; quitting mid-use.
- [ ] **Step 2:** Measure first-key wait over at least 30 switches in a debug build, logging times only. The median must be under 100 ms.
- [ ] **Step 3:** Fix each failure with a Core test first where the rule is in Core. Repeat that line.
- [ ] **Step 4:** Write the README: what it does, permissions, the Karabiner setting, the password field limit. Remove the throwaway test app from `~/Applications` after the user agrees. Commit.
