# Verification record

Evidence is what the app or macOS recorded. "Reported" means a person said it worked and no record backs it up.

## Confirmed, 2026-12-17, macOS 27.2.1

| Check | Evidence |
|---|---|
| Routing, matching, shortcut and status rules | 80 automated tests pass |
| Both permissions work | The app's event tap is listed as enabled |
| Bindings survive a relaunch | Read back from saved settings after several relaunches |
| Focus moves between displays | 23 switches on build ed7d319: median 59 ms, slowest 119 ms |
| Plain letters and arrows are not system shortcuts | Checked against this Mac's live shortcut list |
| Spotlight is recognised as an overlay | Rule checked with Spotlight open and closed, outside the app |
| External keyboard is identified through Karabiner | 492 presses matched on build 1f9e02a |

## Not confirmed

| Check | Where it stands |
|---|---|
| Switching on builds after ed7d319 | Reported. No switch recorded, and no MacBook keyboard press seen |
| Typing in Spotlight from the external keyboard | Reported, same gap |
| At least 30 switches with a median under 100 ms | 23 so far |
| Dialogs, held keys, password fields | Not tested in the app |
| Notes, TextEdit, a Chromium browser, Xcode, Terminal, full screen | Not tested one by one |
| Unplugging, sleep and wake, revoking permission, quitting mid-use | Not tested |
| Dragging keyboards, the menu and VoiceOver in the running app | Not inspected |
| A target app that hangs | Not tested |
