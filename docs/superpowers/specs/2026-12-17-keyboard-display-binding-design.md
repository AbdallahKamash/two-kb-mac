# Two Keyboards: bind each keyboard to a display

Status: approved 2026-12-17. Date: 2026-12-17.

## Intent

One person works on a MacBook with its own screen and keyboard, plus an external
monitor with its own keyboard, and uses several apps at once. They want the
MacBook keyboard to control the app on the MacBook screen and the external
keyboard to control the app on the monitor, without clicking to switch.

Our reading of the why (not stated by them): keep two apps going without losing
their place in either.

## Goals

- Bind a keyboard to a display. Typing on it goes to the window last used there.
- Switching keyboards needs no mouse and loses or reorders no keys.
- Shortcuts such as Cmd+C act on the bound display's window.
- Bindings survive relaunch, unplugging and replugging.
- Native macOS app in Swift.

## Non-goals

- Two people typing at the same instant. macOS gives keyboard focus to one
  window at a time.
- Binding mice or trackpads.
- iPhone, iPad or Vision versions; Mac App Store distribution.
- Remapping keys. Karabiner keeps doing that.
- Launch at login (easy to add later).

## Anti-goals

- Typing into the wrong window. This is worse than dropping a key.
- Leaving the user unable to type. Pausing, quitting or crashing must always
  return the keyboards to normal.
- Storing, logging or transmitting what is typed.

## Approaches

1. **Focus follows the keyboard (chosen by the user).** On a keyboard change,
   hold the key, focus the bound display's last-used window, replay the key.
   Works with ordinary apps; costs a short pause at each change.
2. **Send keys to the unfocused app.** No focus change, but apps handle such
   keys inconsistently.
3. **A second macOS in a virtual machine.** Independent input, but heavy, and
   apps are split across two systems.

## Evidence from the throwaway test (macOS 27.2.1, 2026-12-17)

- The event's undocumented field 87 (sender registry ID) resolved to a device
  for both keyboards. It is reported as zero for some devices on macOS 27, so
  IOHIDManager is the fallback. HID values normally arrived before the event.
  One key in the session had no source from either method.
- 34 focus switches, 0 timeouts. First-key wait: median 58 ms, max 425 ms. At
  most 2 events were held. The user reported all text correct.
- Most switches were between Safari windows; a few involved Music and Finder.
  Wider app coverage is still to be tested.
- Karabiner grabs keyboards and re-emits them as one virtual keyboard. With it
  disabled for the MacBook keyboard only, the MacBook appears as itself and the
  Razer appears as "Karabiner DriverKit VirtualHIDKeyboard". IOHIDManagerOpen
  returns kIOReturnExclusiveAccess because the Razer is seized, yet values from
  the other devices still arrive. Do not treat that result as fatal.

The test code is not part of the product. Rebuild it properly, test-first.

## Behaviour

### Routing

1. Only a non-modifier key-down can start a switch. A bare modifier never does.
2. Unbound keyboard, paused app or disconnected display: the key passes through
   untouched. If the display is connected but has no usable window, discard the
   key, beep and say why in the menu. (Decided by the user.)
3. Bound window already focused: pass through untouched.
4. Otherwise hold the key and everything typed after it, focus the target,
   confirm focus, replay in order. Keys from the other keyboard that arrive
   during a switch stay in order and trigger their own switch afterwards.
5. The target is the window most recently focused on that display. If it has
   closed, minimised, hidden or in another Space, use the frontmost visible
   ordinary window on that display. Typing never switches Space or restores a
   minimised window. A full-screen window counts when it is showing. A window belongs to the display containing its centre.
6. If focus is not confirmed within 600 ms, try once more. If that fails,
   discard the held keys, beep, and show the problem in the menu. Do not
   deliver them elsewhere. The next key tries again. After three failures in a
   row, pause that keyboard's binding, so the keyboard types normally, and say
   so clearly. (Our call: follows from the first two anti-goals.)
7. System-wide shortcuts (app switcher, Spotlight, Mission Control, screenshots,
   media keys) pass through without switching. While Spotlight, a menu or
   another overlay is taking input, including launchers such as Raycast, keys go
   to it. Other apps' global hotkeys cannot be listed, so test common ones; there
   is no exception list in this version.
8. The binding beats the mouse: clicking a window on the other display does not
   change where a bound keyboard types. The click makes that window the target
   for its own display.
9. Both keyboards may be bound to one display. Each keyboard has at most one
   display.
10. A key whose keyboard cannot be identified (for example one typed by another
    app) passes through. Wait at most 20 ms for the fallback to identify it. If
    other keys are being held, it joins them in order and goes where they go.
11. Replayed events keep their flags and are marked so they are never re-routed.

12. Routing is suspended while the setup window has focus, so either keyboard can
    operate it and pressing a key to identify a keyboard types nowhere else.

### Password fields

Secure input hides keys from all apps, so switching cannot happen. Detect it
and change the menu bar icon as well as the menu. The user clicks into the
password field as usual. Accepted limit: while a password field has focus, both
keyboards type into it, and Terminal's Secure Keyboard Entry can keep this on for
long periods. The app can neither redirect nor block those keys.

### Connecting and disconnecting

Identify displays by display UUID. Identify keyboards by vendor, product,
transport and built-in flag, with location only to separate identical models.
Registry IDs are session-only. A binding whose keyboard or display is missing
stays saved, shows as disconnected and resumes when it returns.

### Karabiner

Never edit Karabiner's settings. Its virtual keyboard is bindable and is
labelled with the one keyboard it carries, for example
"Razer Ornata V2 (via Karabiner)". If Karabiner is running and has grabbed more
than one keyboard, explain that one must be turned off under its Devices
settings, and which keyboard appears to be affected. Suspend the virtual
keyboard's binding until that is fixed, since its keys could come from either
keyboard. If Karabiner quits, the external keyboard appears under its own name as
a separate, unbound keyboard; the Karabiner binding resumes when it returns.

## Interface

A menu bar item with no Dock icon, plus one setup window.

Menu: On/Paused switch, current bindings, any problem, Set Up Keyboards, Quit.
The icon differs between on, paused and needs attention.

Setup window:

    Two Keyboards                          On (switch)
    +- Built-in display -+  +- LG FULL HD ---------+
    | MacBook keyboard   |  | Razer Ornata V2      |
    | Types into Notes   |  | Types into Safari    |
    +--------------------+  +----------------------+
    Press a key on a keyboard to identify it.

- Displays are drawn in their real relative arrangement.
- Pressing a key highlights that keyboard. Assign it by dragging it onto a
  display or choosing the display from a menu, so it works without a mouse.
- The target app shown updates live.
- First run explains Accessibility and Input Monitoring in plain words, opens
  the right settings pane, and notices when each is granted or later revoked.
- States to design: no permission, one display, no keyboard bound, bound,
  disconnected, Karabiner conflict, secure input, switch failed, paused.
- Native controls, light and dark, VoiceOver labels, Reduce Motion respected.

Visual design goes through the Impeccable skill when the interface is built.

## Constraints

- Event tapping and window control are incompatible with App Sandbox: turn it
  off, keep hardened runtime on.
- Restrict the target to macOS. The existing project supports other platforms
  and uses the new `project.xcproj` JSON format.
- Use a stable bundle identifier and Apple Development signing, because
  permissions are tied to them.
- Default actor isolation is MainActor; C callbacks need a deliberate
  nonisolated path.
- The tap callback must return quickly. Run the tap on its own thread, keep
  focus state cached from notifications, and do no Accessibility calls in the
  callback. Re-enable the tap if macOS disables it.
- No third-party dependencies.

## Structure

- **Router:** pure state machine. Takes key events, focus changes, bindings and
  clock ticks; returns pass, hold, focus, replay or discard. No system calls.
- **Event tap**, **keyboard identifier**, **window tracker**, **focus switcher**,
  **display catalogue**, **binding store**, **permissions:** thin system adapters.
- **Interface:** menu and setup window, reading one observable app state.

## Verification

- Unit tests for every routing rule, ordering under rapid alternation, timeouts,
  and binding persistence.
- By hand with both keyboards: Notes, TextEdit, Safari, a Chromium browser,
  Xcode, Terminal; two windows of one app; full screen; shortcuts; unplugging
  each device; sleep and wake; revoking permission; quitting mid-use.
- Targets: typical first-key wait under 100 ms, no lost or misplaced keys in
  normal use.

## Left to the builder

File layout, exact copy, icon, animation, storage format, and how overlays and
system shortcuts are detected, as long as the behaviour above holds.
