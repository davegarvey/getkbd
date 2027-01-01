# Design

## Context

See `proposal.md` for motivation. This design builds on PR #44 (`feat/keep-keyboard-on-sleep`), which introduces `keepKeyboardPairedOnSleep: Bool` (default `true`) on `AppSettings` and `OwnershipController.willSleep()`.

Relevant current constraints:
- `SleepMonitor` observes `NSWorkspace.willSleepNotification`, `didWakeNotification`, `screensDidSleepNotification`, and `screensDidWakeNotification`. `willSleepNotification` does not wait for async network I/O before macOS sleeps.
- `IOBluetoothKeyboardController.connect()` requires the other Mac to have removed its bond (Magic Keyboards refuse new pairings while bonded to a sleeping Mac).
- `OwnershipController.automaticClaimReady` is `!isSleeping && monitorPresent && usbHubPresent`. When the active Mac sleeps and releases the keyboard, its display signal drops, the monitor auto-switches to the awake peer, and the peer claims naturally via its local USB hub signal.
- `getkbd` targets macOS 26+ using Swift 6.2 and Apple system frameworks only (no external dependencies).

## Goals / Non-Goals

**Goals:**
- Provide an opt-in sleep mode (**When other Mac is awake**) that releases on sleep only when a matching peer Mac is known to be fresh and ready.
- Keep **Keep paired** (default) and **Always release** strictly local with zero network activity and no Local Network permission prompt.
- Decide synchronously during `willSleep()` from cached peer state so sleep is never delayed or raced against Wi-Fi teardown.
- Default to keeping the keyboard paired on any uncertainty (offline, stale heartbeat, dark wake, screen sleep, permission denied).
- Auto-match peers managing the same keyboard without adding a peer-pairing UI.

**Non-Goals:**
- Monitor input switching / DDC-CI handover between Macs (explicitly out of scope).
- Remote ownership locks or remote-triggered keyboard claims overriding the USB hub signal.
- Guaranteeing atomic cross-Mac Bluetooth handoff if a peer crashes or sleeps immediately after the active Mac releases.
- Shipping an explicit peer-pairing list in Settings.

## Decisions

### 1. Three-option mutually exclusive sleep policy (`SleepBehavior`)

Replace the boolean mental model in `AppSettings` with an enum:
- `keepPaired` (default): never release on sleep while `monitorPresent && usbHubPresent`.
- `releaseWhenPeerReady`: release on sleep only when `peerPresence.isPeerReady` is `true` (and `monitorPresent && usbHubPresent`). Otherwise keep paired.
- `alwaysRelease`: always release on sleep (legacy behavior).

Decode legacy `keepKeyboardPairedOnSleep` when `sleepBehavior` is absent (`true` -> `.keepPaired`, `false` -> `.alwaysRelease`), and keep encoding `keepKeyboardPairedOnSleep` for backward compatibility if desired (`self == .alwaysRelease ? false : true`).

*Alternatives considered:*
- Two dependent toggles (`keepKeyboardPairedOnSleep` + `releaseWhenPeerReady`): rejected because the modes are mutually exclusive and a single picker prevents ambiguous combinations.
- Always-on peer detection with no setting: rejected because users who do not want LAN access should not trigger Local Network permission prompts.

### 2. Cached readiness heartbeat via `Network.framework` (no sleep-time probing)

Introduce `PeerPresenceMonitor` (`@MainActor`) using `NWListener`, `NWBrowser`, and `NWConnection` over Bonjour service `_getkbd._tcp`.

```text
+--------------------+   persistent TCP / framed JSON    +--------------------+
| PeerPresenceMonitor| <-------------------------------> | PeerPresenceMonitor|
| (Mac A)            |   heartbeat every 10s             | (Mac B)            |
|                    |   + push on state change          |                    |
+--------------------+                                   +--------------------+
         |                                                        |
         | isPeerReady (cached, stale > 30s)                      |
         v                                                        v
  OwnershipController                                      OwnershipController
```

Each peer sends a compact JSON message containing:
- `peerID`: ephemeral/random instance UUID (to ignore self-discovery).
- `keyboardHash`: lowercase hex SHA-256 of `normalizedBluetoothIdentifier(configuredKeyboard.identifier)` (via `CryptoKit`).
- `ready`: `Bool`, computed as:
  - `!isSleeping` (system awake, not sleeping or dark wake)
  - `!screensSleeping` (display signal available so the monitor can auto-switch to this Mac)
  - `bluetoothAvailability == .poweredOn`
  - `configuredKeyboard != nil`
- `timestamp` (or monotonic arrival time tracked locally on receiver so clock skew between Macs never matters).

*Why receiver-side monotonic timestamps:* Avoids NTP/clock-skew bugs when checking the 30-second staleness window.

*Alternatives considered:*
- Synchronous probe inside `NSWorkspace.willSleepNotification`: rejected because macOS does not guarantee time for DNS/TCP handshakes during `willSleep`.
- `IORegisterForSystemPower` sleep delay + ACK: deferred as unnecessary complexity for v1; can be revisited only if real-world testing shows cached readiness produces stale releases.

### 3. Auto-match by keyboard hash

Include `keyboardHash` in the message payload (and optionally as a truncated Bonjour TXT record hint) so two Macs running `getkbd` for the same keyboard match automatically without broadcasting the raw Bluetooth address. Ignore self (`peerID == localPeerID`) and peers with a different `keyboardHash`.

### 4. Dark wake and screen sleep handling

- Track `isSystemSleeping` via `SleepMonitor.onWillSleep` / `onDidWake` and `areScreensSleeping` via `SleepMonitor.onScreensDidSleep` / `onScreensDidWake`.
- On `willSleep`, immediately push `ready = false` before sleeping and mark local state sleeping.
- Keep `ready = false` during dark wakes (only set `isSystemSleeping = false` on full `onDidWake`, and require `!areScreensSleeping`).
- On `onDidWake` / `onScreensDidWake` / Bluetooth powered on / keyboard change, recompute `ready` and push immediately.

### 5. Lifecycle gating & `Info.plist`

- Add `NSLocalNetworkUsageDescription` and `NSBonjourServices` (`["_getkbd._tcp"]`) to `Sources/GetKbd/Resources/Info.plist`.
- Start `PeerPresenceMonitor` only when `settings.sleepBehavior == .releaseWhenPeerReady`.
- Stop `PeerPresenceMonitor` and clear cached peer state immediately when switching to `.keepPaired` or `.alwaysRelease`.

## Risks / Trade-offs

- **Interrupted handover (peer dies right after Mac A releases)** -> Accepted residual risk of non-atomic Bluetooth handoff. A short heartbeat interval (10s) and immediate `willSleep` `ready = false` push minimize the window.
- **Monitor auto-switch disabled on the user's monitor** -> If Mac A releases and the monitor does not switch, Mac B will not receive the USB hub signal and will not claim automatically. The Settings copy for **When other Mac is awake** should remain concise and clear; users without auto-switch can choose **Keep paired**.
- **Multiple Macs managing the same keyboard on one LAN** -> Unlikely in normal setups; if any matching peer is fresh and ready, `isPeerReady` is `true`.
- **Local Network permission denied** -> `NWBrowser`/`NWListener` fails or stays empty, so `isPeerReady` remains `false` and `OwnershipController` safely falls back to keeping the keyboard paired.
- **Mac B awake with screens asleep while monitor *would* wake it** -> Conservatively treating `screensSleeping` as not ready favors safety (no stranded keyboard). If hardware testing shows the monitor reliably wakes screen-asleep Macs, this rule can be relaxed later.

## Migration Plan

1. Merge PR #44 (`feat/keep-keyboard-on-sleep`) first.
2. Implement this change on a new branch from updated `main`.
3. Legacy `keepKeyboardPairedOnSleep` decodes cleanly into `SleepBehavior.keepPaired` / `.alwaysRelease`.
4. Rollback simply reverts to PR #44's toggle behavior; no persistent peer-pairing state is created.
