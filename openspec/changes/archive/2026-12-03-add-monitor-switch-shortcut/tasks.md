# Tasks

## 1. Global monitor shortcut

- [x] 1.1 Store the optional binding and register it with macOS. Test settings compatibility and verify that registration handles both F19 and key combinations.
- [x] 1.2 Expose recording and clearing in Settings, route the shortcut through the current menu action, and document per-Mac setup in the README. Test the availability gate.

## 2. Integration checks

- [x] 2.1 Run the focused checks, Swift tests, and release build. Record what was verified with macOS and what still needs the two-Mac setup.

Local verification covered the release build, focused checks, and native registration of bare F19 and Control-Option-F19, including replacement, conflicts, and clearing. The local toolchain lacked XCTest, so the Swift suite runs in PR CI. Physical key delivery and the monitor and keyboard handoff still need a two-Mac hardware check.
