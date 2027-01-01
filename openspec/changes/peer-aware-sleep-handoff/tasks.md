# Tasks

## 1. Prerequisite Baseline

- [x] 1.1 Confirm PR #44 (`feat/keep-keyboard-on-sleep`) is merged into `main` and rebase/branch from updated `main` before starting implementation (`git log -n 5 --oneline` shows the PR #44 merge commit).

## 2. Sleep Behavior Model & Settings Persistence

- [x] 2.1 Add `SleepBehavior` (`keepPaired`, `releaseWhenPeerReady`, `alwaysRelease`) to `Sources/GetKbd/Models.swift` with default `.keepPaired`, backward-compatible decoding from legacy `keepKeyboardPairedOnSleep` (`true` -> `.keepPaired`, `false` -> `.alwaysRelease`), and encoding compatibility; verify with focused XCTest cases in `Tests/GetKbdTests/AppSettingsTests.swift` via `swift test`.
- [x] 2.2 Replace the sleep toggle in `Sources/GetKbd/SettingsView.swift` with a 3-option picker (**Keep paired**, **When other Mac is awake**, **Always release**) wired through `SettingsViewModel` and `AppDelegate`; verify Settings builds cleanly with `swift build` and reflects persisted choices.

## 3. Peer Presence Monitoring

- [x] 3.1 Add `NSLocalNetworkUsageDescription` and `NSBonjourServices` (`["_getkbd._tcp"]`) to `Sources/GetKbd/Resources/Info.plist`; verify plist validity with `plutil -lint Sources/GetKbd/Resources/Info.plist`.
- [x] 3.2 Implement `PeerPresenceTracker` (pure state/staleness/matching logic using SHA-256 of normalized keyboard Bluetooth address, self-`peerID` filtering, receiver-side monotonic timestamps, and 30-second staleness window) and `PeerPresenceMonitor` (`Network.framework` `NWListener`, `NWBrowser`, `NWConnection`, 10-second heartbeat, immediate push on readiness changes); verify matching, dark-wake/screen-sleep, Bluetooth-off, and staleness rules with focused XCTest coverage via `swift test`.

## 4. Ownership & Lifecycle Integration

- [x] 4.1 Update `Sources/GetKbd/OwnershipController.swift` to evaluate `SleepBehavior` and cached `isPeerReady` inside `willSleep()` (retaining pairing for `.keepPaired` and for `.releaseWhenPeerReady` whenever no matching peer is fresh and ready; releasing when hub/display absent, `.alwaysRelease`, or `.releaseWhenPeerReady` with a ready peer); verify all state combinations with focused XCTest cases in `Tests/GetKbdTests/OwnershipControllerTests.swift` via `swift test`.
- [x] 4.2 Wire `PeerPresenceMonitor` lifecycle in `Sources/GetKbd/AppDelegate.swift` so discovery/advertising starts only when `sleepBehavior == .releaseWhenPeerReady`, stops immediately on mode change or quit, pushes `ready = false` on `willSleep` and `screensDidSleep`, and updates readiness on `didWake`, `screensDidWake`, Bluetooth availability changes, and keyboard reconfiguration; verify with `swift build` and `swift test`.

## 5. Verification

- [ ] 5.1 Run full automated checks (`swift test && ./scripts/build-app.sh`) and confirm zero errors.
- [ ] 5.2 Manually verify on two Macs sharing the keyboard and monitor: (a) **Keep paired** and **Always release** trigger no Local Network prompt; (b) **When other Mac is awake** with Mac B powered off retains the bond on Mac A sleep and resumes on wake without power-cycling; (c) **When other Mac is awake** with Mac B awake and screens on releases on Mac A sleep so monitor auto-switch lets Mac B claim naturally; (d) **When other Mac is awake** with Mac B asleep/screens asleep retains the bond on Mac A sleep.

## Workflow follow-up

- Archive the change once implementation and verification are complete.
- Update or close issue #45 to link the shipped behavior.
