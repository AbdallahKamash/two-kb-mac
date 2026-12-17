# Product

<!-- impeccable:product-schema 1 -->

Source: the approved spec, `docs/superpowers/specs/2026-12-17-keyboard-display-binding-design.md`.

## Platform

macos

## Users

One person at a desk with an open MacBook and an external monitor that has its own keyboard, working in several apps at once.

## Product Purpose

Each keyboard types into the app on its own display, so changing screens needs no mouse. Success is forgetting the app is there.

## Positioning

Keyboard-sharing tools join several computers to one keyboard. This does the reverse: several keyboards on one Mac, each with its own display.

## Operating Context

Lives in the menu bar. The setup window is opened once, then rarely: when hardware changes or something needs fixing.

## Capabilities and Constraints

- Only one window can have focus, so two people cannot type at the same moment.
- Needs Accessibility and Input Monitoring.
- While a password field is active, macOS hides keys from the app and switching stops.
- Karabiner must not control more than one keyboard. The app explains this and never changes Karabiner.
- Say "display", "keyboard" and "types into". A keyboard without a display "types normally".

## Product Principles

1. Never type into the wrong window.
2. Pausing or quitting always gives normal keyboards back.
3. Say what is wrong and how to fix it, in one place.
4. Never record what is typed.

## Accessibility & Inclusion

Fully usable by keyboard and VoiceOver, in light and dark, with Reduce Motion respected. State is never shown by colour alone.
