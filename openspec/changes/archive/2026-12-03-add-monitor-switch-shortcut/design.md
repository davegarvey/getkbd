# Design

## Context

Menu status already determines whether switching to the other Mac is available. The app delegate sends the command and the hub transition drives keyboard handoff.

## Goals

Use the same menu action for global shortcuts and menu clicks. Keep bindings local to each Mac.

## Decisions

- Register a single global hotkey with macOS. Menu key equivalents depend on app focus, and a global event monitor would observe unrelated keystrokes.
- Capture a key only while the Settings recorder is active. Show its binding in Settings and preserve the previous registration until a replacement succeeds.
- Dispatch on key release so holding the shortcut produces one request and keyboard handoff starts after the user has released the key.
- Store an optional virtual key code and modifiers alongside existing settings. Older settings load with the shortcut unset.

## Risks and trade-offs

macOS or another app can reserve the combination. Surface registration failures in Settings and keep the prior binding when a replacement fails. With the same binding on both Macs, the keyboard's existing handoff determines which Mac sees the next press.
