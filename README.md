# Two Keyboards

A macOS menu bar app that gives each keyboard its own display. Type on the MacBook keyboard and it goes to the window you last used on the MacBook screen. Type on the external keyboard and it goes to the window you last used on the monitor. No clicking to switch.

## Install

1. Download **Two-Keyboards-Beta-1.zip** from the [releases page](https://github.com/AbdallahKamash/two-keyboards-mac/releases) and unzip it.
2. Move **Two Keyboards.app** to your Applications folder and open it.

Needs macOS 27.2.1 or later on a Mac with Apple silicon.

> [!NOTE]
> **Beta builds aren't notarized yet.** The first time you open the app, macOS will block it. Go to **System Settings → Privacy & Security** and click **Open Anyway**. You only need to do this once.

## Setting up

1. Open the app and allow **Accessibility** and **Input Monitoring** when it asks.
2. Press a key on a keyboard to see which one it is.
3. Drag it to a display, or choose the display from its menu.

Pause it at any time from the menu bar. Pausing or quitting gives you normal keyboards back.

## Good to know

- **One window at a time.** macOS gives keyboard focus to a single window, so two people cannot type at the same moment.
- **Password fields.** While one is active, macOS hides keys from other apps. Both keyboards type into it until you leave it. Terminal's Secure Keyboard Entry does the same.
- **No window on a display.** Keys typed for that display are dropped with a beep, so they never land in the wrong app.
- **Karabiner-Elements.** It merges the keyboards it controls into one. Turn off "Modify events" under Devices for all but one keyboard.
- **Privacy.** What you type is never saved, logged or sent.

## Building

Needs macOS 27.2.1 and Xcode 27.

```bash
xcodebuild -project two-keyboards-mac.xcodeproj -scheme two-keyboards-mac -destination 'platform=macOS' -derivedDataPath build build
```

Run the routing tests:

```bash
swift test
```

The routing rules are in `two-keyboards-mac/Core` and make no system calls. The design is in `docs/superpowers/specs`.

The app uses two undocumented macOS details, so it cannot go on the Mac App Store and a macOS update could break it: the event field that names the sending keyboard, and the link between an Accessibility window and its window number.

## License

Copyright © 2026 Abdallah Kamash. **All rights reserved.**

This code is not open source. You may not use, copy, modify or distribute any
part of it without written permission from me. You are welcome to
download and use the published releases. See [LICENSE](LICENSE).
