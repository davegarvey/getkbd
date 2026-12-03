# Proposal

## Why

Switching the shared monitor from the menu interrupts whatever the user is doing. A configurable system-wide shortcut lets them switch from any app and use a spare function key such as F19.

## What Changes

- Add a Settings control to record, replace, or clear one shortcut for **Switch Monitor to Other Mac**.
- Save the shortcut on each Mac and allow unmodified function keys and supported key combinations.
- Use the existing monitor action and its availability rules when the shortcut fires.

## Capabilities

### New Capabilities

### Modified Capabilities

- `configuration-and-controls`: Configure and use a system-wide shortcut for switching the monitor.

## Impact

Affects macOS shortcut registration, Settings, and dispatch of the existing monitor action.
