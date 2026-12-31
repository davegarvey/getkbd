# keyboard-handoff Specification

## Purpose

Define how getkbd moves one locally paired Bluetooth keyboard between two Macs
using the selected monitor KVM's local USB hub signal.

## Requirements

### Requirement: Claim and release the selected Bluetooth keyboard

The system SHALL make the selected Bluetooth keyboard connected to this Mac when
claiming it, and SHALL remove this Mac's Bluetooth pairing when releasing it so
the old Mac does not immediately reconnect.

#### Scenario: Claim an already connected keyboard

- **WHEN** the selected keyboard is already paired and connected to this Mac
- **THEN** a claim SHALL succeed without creating a new pairing

#### Scenario: Claim a keyboard that is paired here but reported disconnected

- **WHEN** a claim is requested and the selected keyboard is still paired to this
  Mac but not reported as connected, for example because macOS reported a
  disconnect to getkbd when its pairing session ended
- **THEN** getkbd SHALL first open a connection over the existing pairing and,
  if the keyboard is connected and paired within five seconds, the claim SHALL
  succeed without removing the pairing
- **AND** only if that fails SHALL getkbd continue as for a keyboard claimed from
  another Mac

#### Scenario: Claim a keyboard from another Mac

- **WHEN** a claim is requested for a resolvable selected keyboard that is not
  connected locally
- **THEN** getkbd SHALL remove the local pairing if present, wait for the
  handoff to settle, pair the keyboard, open its connection, and verify that it
  is paired and connected locally

#### Scenario: Release a connected keyboard

- **WHEN** a release is requested for a resolvable selected keyboard
- **THEN** getkbd SHALL remove the local Bluetooth pairing and verify that the
  keyboard is neither paired nor connected to this Mac

#### Scenario: Keyboard cannot be resolved

- **WHEN** no keyboard is selected or the selected Bluetooth device cannot be
  resolved
- **THEN** the operation SHALL fail without claiming a device and SHALL expose a
  user-readable error

### Requirement: Use the local KVM USB hub as the automatic ownership signal

The system SHALL treat the presence of the selected USB hub group as the automatic
active-input signal. The selected external display SHALL be a joint safety
condition, not an ownership signal. Automatic claim readiness SHALL require the
Mac to be awake, the selected display to be online, and the hub group to be
present locally.

#### Scenario: KVM signal becomes active

- **WHEN** the selected display is online and the hub group becomes stably
  present locally while the Mac is awake
- **THEN** getkbd SHALL schedule a delayed keyboard claim attributed to the USB hub

#### Scenario: KVM safety signal disappears

- **WHEN** the selected display is offline or the hub group is absent
- **THEN** getkbd SHALL request release of the selected keyboard regardless of any
  manual preference and SHALL leave display configuration unchanged

#### Scenario: Keyboard is paired but not connected

- **WHEN** release is required and the selected keyboard is paired to this Mac
  but not connected, for example because Bluetooth was off or the keyboard is
  asleep
- **THEN** getkbd SHALL remove this Mac's pairing as it would for a connected
  keyboard

#### Scenario: Bluetooth comes back on

- **WHEN** Bluetooth becomes available, release is required, and the selected
  keyboard is still paired to this Mac
- **THEN** getkbd SHALL remove the pairing without waiting for another signal
  change

#### Scenario: Both Macs see the selected hub

- **WHEN** a hub in the group is simultaneously visible to both Macs
- **THEN** each local instance SHALL rely only on its local signal and SHALL not
  claim that a remote ownership lock exists

#### Scenario: Hub presence flaps during an input switch

- **WHEN** USB notifications rapidly alternate between present and absent
- **THEN** getkbd SHALL debounce the hub-group condition before changing the
  automatic ownership target

### Requirement: Preserve display configuration during handoff

During keyboard handoff, getkbd SHALL preserve display enablement, mirroring,
display modes, and the relative arrangement of displays. When the main-display
preference is enabled and KVM automation is configured, getkbd SHALL use the
stable hub-group signal to choose the preferred primary display: the selected
external display when the group is present, or the active built-in display when
the group is absent. getkbd SHALL treat a primary-display change reported by
display reconfiguration, including wake restoration, as a reconciliation trigger
even when the set of active displays is unchanged. getkbd SHALL not enumerate,
move, or persist application windows; macOS SHALL remain responsible for normal
window relocation resulting from a primary-display change.

#### Scenario: USB hub changes while the display remains online

- **WHEN** the hub group appears or disappears while the selected display
  remains online and the main-display preference is enabled
- **THEN** getkbd SHALL synchronize the preferred primary display according to the
  stable hub-group condition, SHALL proceed with the existing keyboard ownership
  behavior, and SHALL leave display enablement, mirroring, modes, and relative
  arrangement unchanged

#### Scenario: USB hub disappears while the built-in display is active

- **WHEN** the hub group becomes stably absent while the selected display
  remains online, the built-in display is active, and the main-display preference
  is enabled
- **THEN** getkbd SHALL make the built-in display primary, SHALL proceed with the
  existing keyboard ownership behavior, and SHALL leave display enablement,
  mirroring, modes, and relative arrangement unchanged

#### Scenario: USB hub disappears during clamshell use

- **WHEN** the hub group becomes stably absent while the selected display
  remains online and the built-in display is inactive
- **THEN** getkbd SHALL not attempt to make the built-in display primary and SHALL
  leave the active external display configuration unchanged

#### Scenario: Main-display preference is disabled

- **WHEN** the main-display preference is disabled
- **THEN** getkbd SHALL not change the primary display for any hub transition,
  wake, startup, or display reconfiguration, SHALL leave the current primary
  display as it is at the moment the preference is disabled, and SHALL continue
  keyboard handoff unchanged

#### Scenario: Main-display preference is enabled

- **WHEN** the user enables the main-display preference while KVM automation is
  configured
- **THEN** getkbd SHALL synchronize the preferred primary display from the current
  stable hub-group condition without waiting for another hub transition

#### Scenario: User manually releases the keyboard

- **WHEN** the user chooses Release Keyboard
- **THEN** getkbd SHALL release the keyboard without changing the preferred primary
  display solely because of the manual action

#### Scenario: Closed-lid active use

- **WHEN** the Mac has no active built-in display but the selected external display
  and hub group are present
- **THEN** getkbd SHALL allow the external display to remain enabled and primary,
  SHALL not require mirroring, and SHALL not attempt to activate the built-in
  display

#### Scenario: Selected display is offline

- **WHEN** the selected display is not online
- **THEN** getkbd SHALL not attempt display configuration and SHALL not
  automatically claim the keyboard

#### Scenario: Primary-display configuration fails

- **WHEN** macOS rejects or cannot verify a requested primary-display change
- **THEN** getkbd SHALL leave keyboard claim or release behavior independent of
  that failure and SHALL not fail an otherwise eligible keyboard handoff because
  of display-role configuration

#### Scenario: Application-scoped display role ends

- **WHEN** getkbd terminates after applying a primary-display change
- **THEN** getkbd SHALL not persist that primary-display change as permanent
  display configuration

#### Scenario: macOS restores a different primary display

- **WHEN** display reconfiguration, including wake restoration, makes a different
  active display primary while the selected display remains online and the
  main-display preference is enabled
- **THEN** getkbd SHALL wait for the display state to settle, evaluate the current
  stable hub-group condition, and synchronize the preferred primary display
  without waiting for another USB-hub transition or changing display enablement,
  mirroring, modes, or relative arrangement

### Requirement: Reconcile ownership changes and retry automatic operations

The system SHALL converge toward the latest desired keyboard state after an
in-flight operation and SHALL retry eligible automatic failures. Automatic release
retries SHALL be bounded. Automatic claim retries SHALL run sequentially, SHALL
give the keyboard a rapid recovery period before backing off, and SHALL then
continue at a slow interval for as long as the claim remains eligible. The system SHALL let the
user restart a claim immediately while one is in progress or awaiting retry.

#### Scenario: Sensor reverses during a claim

- **WHEN** the USB hub disappears while a claim is in flight
- **THEN** getkbd SHALL finish the current operation and then reconcile toward the
  disconnected state

#### Scenario: Automatic operation fails temporarily

- **WHEN** an automatic claim or release fails while its triggering condition
  remains valid
- **THEN** getkbd SHALL retry claims using the fast recovery window, backoff and
  slow retries, SHALL retry releases twice one second apart, and SHALL stop retrying
  when the triggering condition no longer applies

#### Scenario: Automatic claim retries during the fast recovery window

- **WHEN** an automatic claim fails while the monitor and selected USB hub
  conditions remain eligible
- **THEN** getkbd SHALL start the next claim as soon as the failed claim finishes
  for the first two minutes of the retry cycle, SHALL keep no more than one claim
  in flight, and SHALL start no more than one claim in any five-second interval

#### Scenario: Automatic claim backs off after the fast recovery window

- **WHEN** automatic claims continue to fail after the first two minutes of the
  retry cycle while the monitor and selected USB hub conditions remain eligible
- **THEN** getkbd SHALL retry after waits of 15 seconds, 30 seconds, and 60
  seconds, in that order

#### Scenario: Automatic claim keeps failing after backoff

- **WHEN** the backoff retries have failed and the monitor and selected USB hub
  conditions remain eligible
- **THEN** getkbd SHALL retry the claim every five minutes until it succeeds, the
  conditions stop being eligible, or the user chooses a manual action

#### Scenario: Manual action overrides an automatic intent

- **WHEN** Get Keyboard or Release Keyboard is selected
- **THEN** getkbd SHALL replace the current automatic target with the requested
  manual target until a subsequent local sensor transition or restart

#### Scenario: User restarts a claim that is awaiting retry

- **WHEN** the user chooses Try Now while an automatic claim retry is scheduled
- **THEN** getkbd SHALL cancel the scheduled retry, start a claim immediately,
  and SHALL keep the current automatic or manual target

#### Scenario: User restarts a claim that is in progress

- **WHEN** the user chooses Try Now while a claim is waiting for the keyboard to
  pair
- **THEN** getkbd SHALL stop that pairing attempt and start a new claim
  immediately after it stops

#### Scenario: Claim started with Try Now fails

- **WHEN** a claim started with Try Now fails while its automatic triggering
  condition remains valid
- **THEN** getkbd SHALL resume the automatic retry cycle from its fast recovery
  window

#### Scenario: Local signal becomes eligible again after retry failures

- **WHEN** a monitor or selected USB hub transition makes the automatic claim
  condition eligible again after a failed or exhausted retry cycle
- **THEN** getkbd SHALL reset the retry cycle and begin a new automatic claim
  without waiting for the previous cycle's backoff

### Requirement: Preserve safe behavior across sleep and restart

The system SHALL cancel pending automatic claims before sleep and SHALL either
keep the keyboard paired (when **Keep keyboard paired on sleep** is enabled and
both the selected display and USB hub group are present) or release the keyboard
before sleep (when the setting is disabled or either signal is absent). The
system SHALL re-evaluate local conditions after wake or application restart,
releasing the keyboard on wake if the monitor or USB hub group is no longer
present. When the selected display and
signals are available, this re-evaluation SHALL also synchronize the preferred
primary display without changing display modes, enablement, mirroring, or relative
arrangement. After wake, getkbd SHALL defer primary-display decisions until the
display state has settled and SHALL use the latest stable local signals rather
than making a decision from stale cached wake state. Display-only sleep SHALL
suspend primary-display changes without itself releasing the keyboard. Display-only
wake SHALL refresh USB state and force primary-display reconciliation after
the display state settles, even if the active display set and hub signal are unchanged.

#### Scenario: Mac prepares to sleep with keep-paired enabled and hub present

- **WHEN** the Mac is preparing to sleep, **Keep keyboard paired on sleep** is
  enabled, and the selected display and USB hub group are present
- **THEN** getkbd SHALL keep the local Bluetooth pairing, cancel pending
  automatic claims, and SHALL not attempt a primary-display change during sleep
  preparation

#### Scenario: Mac prepares to sleep when releasing on sleep

- **WHEN** the Mac is preparing to sleep and either **Keep keyboard paired on
  sleep** is disabled or the selected display or USB hub group is absent
- **THEN** getkbd SHALL release the selected keyboard, cancel pending automatic
  claims, and SHALL not attempt a primary-display change during sleep preparation

#### Scenario: Mac wakes

- **WHEN** the Mac wakes
- **THEN** getkbd SHALL refresh the keyboard state and USB hub, use the refreshed
  stable hub condition for keyboard ownership, and defer the primary-display
  decision until the display state has settled before updating the preferred
  primary display

#### Scenario: Application starts or restarts

- **WHEN** getkbd starts with configured display and USB-hub selections
- **THEN** getkbd SHALL evaluate the current local signals and synchronize the
  preferred primary display without waiting for a new USB transition

#### Scenario: Application quits

- **WHEN** getkbd quits
- **THEN** getkbd SHALL not release the keyboard as a quit side effect and SHALL
  not persist an application-scoped primary-display change as permanent display
  configuration

#### Scenario: Screens wake while the monitor belongs to the other Mac

- **WHEN** screens wake without a system wake, the selected monitor is online,
  the hub group is absent, the built-in display is active, and main-display switching is enabled
- **THEN** getkbd SHALL make the built-in display primary after display state settles
  without requiring a new USB transition or moving windows directly

#### Scenario: Screens wake while this Mac has the monitor

- **WHEN** screens wake without a system wake and the selected monitor and hub group
  are present with main-display switching enabled
- **THEN** getkbd SHALL make the selected external display primary after display state settles

#### Scenario: Screen sleep preserves keyboard ownership

- **WHEN** only the screens sleep or wake and the USB ownership signal is unchanged
- **THEN** getkbd SHALL not reset keyboard ownership or manual intent solely because
  of that screen event and SHALL defer primary-display changes while the screens sleep

### Requirement: Change keyboard selection without orphaning the old device

The system SHALL release the currently selected keyboard before applying a
different keyboard selection when that keyboard is connected or paired locally.

#### Scenario: Previous keyboard releases successfully

- **WHEN** the selected keyboard is changed while the previous keyboard is
  connected or paired locally
- **THEN** getkbd SHALL release the previous keyboard, apply the new selection,
  and evaluate the current local KVM conditions for the new keyboard

#### Scenario: Previous keyboard cannot be released

- **WHEN** release of the previous keyboard fails during a selection change
- **THEN** getkbd SHALL keep the previous selection and show a user-readable
  reconfiguration error

### Requirement: Keep ordinary switching local and signal-driven

The system SHALL use only local Bluetooth, USB, display, sleep, and wake signals
for ordinary automatic and manual handoff. It SHALL not require a network
connection, paired peer, remote lock, or remote status exchange.

#### Scenario: Network is unavailable

- **WHEN** the Mac has no network connectivity
- **THEN** local manual and automatic handoff behavior SHALL continue normally

### Requirement: Recover from a Bluetooth service restart

The system SHALL detect, using only unprivileged local process information, when
macOS's Bluetooth service has restarted since getkbd started, and SHALL relaunch
getkbd so that keyboard claims use a fresh Bluetooth session. A relaunch SHALL not
claim or release the keyboard by itself and SHALL happen at most once in any
10-minute period. Detections, relaunches and skipped relaunches SHALL be logged.

#### Scenario: Bluetooth service restarts while getkbd is idle

- **WHEN** the Bluetooth service has a different process identity from the one
  recorded at getkbd's start and no keyboard operation is in progress
- **THEN** getkbd SHALL relaunch within one minute, and the new instance SHALL
  evaluate the current local signals as on any start

#### Scenario: Claim is due after a restart

- **WHEN** a keyboard claim is about to start and the Bluetooth service has
  restarted since getkbd started
- **THEN** getkbd SHALL relaunch instead of starting the claim, and the new
  instance SHALL claim according to the current signals

#### Scenario: Release is due after a restart

- **WHEN** a keyboard release is about to start and the Bluetooth service has
  restarted since getkbd started
- **THEN** getkbd SHALL attempt the release first and SHALL relaunch after it
  finishes, so that a pairing is not left behind on this Mac

#### Scenario: Mac is sleeping or preparing to sleep

- **WHEN** a relaunch would be due while the Mac is preparing to sleep or asleep
- **THEN** getkbd SHALL defer the relaunch until after wake

#### Scenario: Operation in progress when a restart is detected

- **WHEN** a restart is detected while a keyboard claim or release is in progress
- **THEN** getkbd SHALL let the operation finish and SHALL relaunch afterwards

#### Scenario: Claims get no answer from Bluetooth

- **WHEN** two consecutive automatic claims end at getkbd's pairing timeout without
  any result from Bluetooth
- **THEN** getkbd SHALL relaunch even if no Bluetooth service restart was detected

#### Scenario: Relaunch limit reached

- **WHEN** a relaunch would be due less than 10 minutes after the previous one
- **THEN** getkbd SHALL not relaunch, SHALL log that the relaunch was skipped, and
  SHALL continue its normal claim and retry behavior

#### Scenario: getkbd is not running from an app bundle

- **WHEN** a relaunch would be due and getkbd cannot identify an application bundle
  to start again
- **THEN** getkbd SHALL log the detection and SHALL continue without relaunching
