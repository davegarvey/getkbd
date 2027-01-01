# Proposal

## Why

In a two-Mac setup sharing one Magic Keyboard and KVM monitor, releasing the keyboard unconditionally on sleep leaves it unclaimed and forces a manual power cycle when the other Mac is off or asleep. PR #44 adds a zero-network setting to keep the keyboard paired on sleep, which eliminates the power cycle when the other Mac is off, but creates a static tradeoff: a sleeping Mac holding the pairing prevents the other Mac from claiming the keyboard.

An opt-in, peer-aware sleep mode lets `getkbd` release the keyboard on sleep only when another Mac managing the same keyboard is genuinely awake and ready to take over through the monitor's auto-switch, while defaulting to keeping the pairing whenever peer readiness cannot be confirmed.

## What Changes

- Add a mutually exclusive sleep behavior setting in Settings replacing the standalone sleep toggle after PR #44 merges:
  - **Keep paired** (default; no network access or Local Network permission prompt)
  - **When other Mac is awake** (opt-in peer detection; releases on sleep only when a matching peer is fresh and ready, otherwise keeps paired)
  - **Always release** (legacy behavior; no network access or Local Network permission prompt)
- Add optional local-network peer presence monitoring (`_getkbd._tcp` via `Network.framework`) active only when **When other Mac is awake** is selected.
- Auto-match peers using a SHA-256 hash of the normalized configured keyboard Bluetooth address so no explicit peer-pairing UI is required.
- Keep the existing USB-hub-driven claim model on the receiving Mac: when the active Mac sleeps and releases the keyboard, its display signal drops, the monitor auto-switches to the awake peer, and the peer claims the keyboard via its existing local hub signal.
- Keep monitor input handover out of scope for this change.
- Preserve backward compatibility with PR #44's `keepKeyboardPairedOnSleep` boolean when decoding older settings.

## Capabilities

### New Capabilities

None — this extends the existing sleep handoff and settings capabilities.

### Modified Capabilities

- `keyboard-handoff`: Extend sleep-time retention/release rules to support the opt-in peer-aware mode (release on sleep only when a matching peer is fresh and ready; retain on any uncertainty) and relax the local-only requirement strictly for the opt-in peer-presence guard.
- `configuration-and-controls`: Persist and expose the 3-option sleep behavior picker (`Keep paired`, `When other Mac is awake`, `Always release`) in Settings, starting peer presence monitoring only when the peer-aware mode is selected.

## Impact

- **Dependency / sequencing:** Merge PR #44 (`feat/keep-keyboard-on-sleep`) first as the zero-network baseline.
- **Settings & model:** `Sources/GetKbd/Models.swift`, `Sources/GetKbd/SettingsStore.swift`, `Sources/GetKbd/SettingsView.swift`.
- **Ownership & lifecycle:** `Sources/GetKbd/OwnershipController.swift`, `Sources/GetKbd/AppDelegate.swift`, `Sources/GetKbd/SleepMonitor.swift`.
- **New component:** Peer presence monitor (e.g., `Sources/GetKbd/PeerPresenceMonitor.swift`) using `Network.framework` (`NWListener`, `NWBrowser`, `NWConnection`) and `CryptoKit` for hashing the normalized keyboard address.
- **App metadata:** `Sources/GetKbd/Resources/Info.plist` (`NSLocalNetworkUsageDescription` and `NSBonjourServices` for `_getkbd._tcp`).
- **Tests:** Focused XCTest coverage for the sleep policy enum/decoding, `OwnershipController` sleep decisions across peer states, and peer readiness evaluation/staleness.
