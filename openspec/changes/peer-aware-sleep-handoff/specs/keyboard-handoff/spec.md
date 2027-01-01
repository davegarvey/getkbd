# Spec Delta

## MODIFIED Requirements

### Requirement: Preserve safe behavior across sleep and restart

The system SHALL cancel pending automatic claims before sleep and SHALL either
keep the keyboard paired or release it according to the configured sleep
behavior and local signals, defaulting to keeping it paired whenever
**When other Mac is awake** cannot confirm a fresh, ready peer. The system SHALL
re-evaluate local conditions after wake or restart, defer primary-display
changes until display state settles, preserve keyboard ownership across
display-only sleep, and refresh USB and primary-display state on display wake.

#### Scenario: Mac prepares to sleep

- **WHEN** the Mac is preparing to sleep
- **THEN** getkbd SHALL cancel pending automatic claims, SHALL not attempt a
  primary-display change during sleep preparation, and SHALL keep or release
  the selected keyboard according to the configured sleep behavior and local
  signals

#### Scenario: Mac prepares to sleep with Keep paired selected and hub present

- **WHEN** the Mac is preparing to sleep, **Keep paired** is selected, and the
  selected display and USB hub group are present
- **THEN** getkbd SHALL keep the local Bluetooth pairing, cancel pending
  automatic claims, and SHALL not attempt a primary-display change during sleep
  preparation

#### Scenario: Mac prepares to sleep with Always release selected

- **WHEN** the Mac is preparing to sleep and **Always release** is selected
- **THEN** getkbd SHALL release the selected keyboard, cancel pending automatic
  claims, and SHALL not attempt a primary-display change during sleep
  preparation

#### Scenario: Mac prepares to sleep with hub or display absent

- **WHEN** the Mac is preparing to sleep and either the selected display or the
  USB hub group is absent
- **THEN** getkbd SHALL release the selected keyboard, cancel pending automatic
  claims, and SHALL not attempt a primary-display change during sleep
  preparation

#### Scenario: Mac prepares to sleep with peer-aware mode and ready peer

- **WHEN** the Mac is preparing to sleep, **When other Mac is awake** is
  selected, the selected display and USB hub group are present, and a matching
  peer Mac is fresh and ready
- **THEN** getkbd SHALL release the selected keyboard, cancel pending automatic
  claims, and SHALL not attempt a primary-display change during sleep
  preparation

#### Scenario: Mac prepares to sleep with peer-aware mode and no ready peer

- **WHEN** the Mac is preparing to sleep, **When other Mac is awake** is
  selected, the selected display and USB hub group are present, and no matching
  peer Mac is fresh and ready (for example because the peer is off, asleep, in
  dark wake, stale, offline, or Local Network permission is denied)
- **THEN** getkbd SHALL keep the local Bluetooth pairing, cancel pending
  automatic claims, and SHALL not attempt a primary-display change during sleep
  preparation

#### Scenario: Mac wakes

- **WHEN** the Mac wakes
- **THEN** getkbd SHALL refresh the keyboard state and USB hub, use the
  refreshed stable hub condition for keyboard ownership, and defer the
  primary-display decision until the display state has settled before updating
  the preferred primary display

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
  the hub group is absent, the built-in display is active, and main-display
  switching is enabled
- **THEN** getkbd SHALL make the built-in display primary after display state
  settles without requiring a new USB transition or moving windows directly

#### Scenario: Screens wake while this Mac has the monitor

- **WHEN** screens wake without a system wake and the selected monitor and hub
  group are present with main-display switching enabled
- **THEN** getkbd SHALL make the selected external display primary after display
  state settles

#### Scenario: Screen sleep preserves keyboard ownership

- **WHEN** only the screens sleep or wake and the USB ownership signal is
  unchanged
- **THEN** getkbd SHALL not reset keyboard ownership or manual intent solely
  because of that screen event and SHALL defer primary-display changes while the
  screens sleep

### Requirement: Keep ordinary switching local and signal-driven

The system SHALL use only local Bluetooth, USB, display, sleep, and wake signals
for ordinary automatic and manual handoff. It SHALL not require a network
connection, paired peer, remote lock, or remote status exchange for **Keep
paired** or **Always release** modes, and SHALL not allow peer presence to
override local USB-hub ownership signals when claiming the keyboard.

#### Scenario: Network is unavailable

- **WHEN** the Mac has no network connectivity
- **THEN** local manual and automatic handoff behavior SHALL continue normally,
  and **When other Mac is awake** SHALL safely retain the keyboard pairing on
  sleep

#### Scenario: Peer presence does not trigger claims

- **WHEN** **When other Mac is awake** is selected and a matching peer Mac
  reports itself as unavailable or going to sleep
- **THEN** getkbd SHALL continue to claim the keyboard only according to its
  local display and USB-hub signals

## ADDED Requirements

### Requirement: Auto-match peers by configured keyboard identity

When **When other Mac is awake** is selected, the system SHALL discover other
`getkbd` instances on the local network and SHALL match only peers configured
with the same keyboard identity, represented as a cryptographic hash rather than
the raw Bluetooth address.

#### Scenario: Matching peer on the local network

- **WHEN** another Mac running `getkbd` in **When other Mac is awake** mode is
  configured with the same keyboard address
- **THEN** the two Macs SHALL recognise each other as matching peers without
  requiring explicit peer pairing in Settings

#### Scenario: Different keyboard on the local network

- **WHEN** another Mac running `getkbd` on the same network is configured with a
  different keyboard address
- **THEN** getkbd SHALL ignore that Mac's readiness reports

### Requirement: Report peer readiness only when genuinely ready to take over

When **When other Mac is awake** is selected, a Mac SHALL report itself as ready
only while it is awake, its screens are awake, Bluetooth is powered on, and a
keyboard is configured. A Mac SHALL stop considering a peer ready once its last
readiness report is older than the staleness window.

#### Scenario: Peer enters sleep or screen sleep

- **WHEN** a matching peer prepares to sleep, enters dark wake, or puts its
  screens to sleep
- **THEN** that peer SHALL NOT be treated as ready to take over on sleep

#### Scenario: Peer heartbeat becomes stale

- **WHEN** no fresh readiness report has been received from a matching peer
  within the staleness window
- **THEN** getkbd SHALL treat the peer as not ready and SHALL keep the keyboard
  paired on sleep
