# Spec Delta

## MODIFIED Requirements

### Requirement: Persist local application settings

The system SHALL persist the selected keyboard, external display, USB hub group,
the known connections of that display with each connection's learned monitor
inputs, main-display preference, sleep behavior preference, and launch-at-login
preference between runs.

#### Scenario: First run has no saved settings

- **WHEN** no valid getkbd settings are stored
- **THEN** getkbd SHALL use unset keyboard, display, and USB hub group
  selections, no learned monitor inputs, an enabled main-display preference,
  **Keep paired** sleep behavior, and enabled launch at login

#### Scenario: Valid settings are stored

- **WHEN** valid settings are present in local preferences
- **THEN** getkbd SHALL restore them at startup

#### Scenario: Stored settings are incomplete

- **WHEN** older settings omit a current local setting
- **THEN** getkbd SHALL retain the decodable device values, SHALL use the default
  for each missing preference, and SHALL require setup only for missing
  selections

#### Scenario: Stored settings contain legacy keepKeyboardPairedOnSleep boolean

- **WHEN** stored settings contain `keepKeyboardPairedOnSleep` without the new
  sleep behavior field
- **THEN** getkbd SHALL decode `true` as **Keep paired** and `false` as
  **Always release**

#### Scenario: Settings from an earlier version are stored

- **WHEN** stored settings contain a single selected USB hub or a keyboard
  shortcut
- **THEN** getkbd SHALL treat the single hub as a hub group of one and SHALL
  ignore the shortcut without requiring setup again

#### Scenario: Settings without monitor connections are stored

- **WHEN** stored settings contain learned inputs but no monitor connections
- **THEN** getkbd SHALL treat them as the inputs of a single connection of the
  selected display

#### Scenario: An earlier version reads current settings

- **WHEN** an earlier version of getkbd reads settings written by this version
- **THEN** it SHALL find the hub group and the inputs learned for the originally
  selected display

### Requirement: Change settings in a compact form

The settings window SHALL present a compact form that allows the user to change
the keyboard and external display, repeat monitor-switch setup, change the
main-display preference, change the sleep behavior preference, and change the
launch-at-login preference. It SHALL not contain manual keyboard controls or
explanatory text about internal detection.

#### Scenario: Keyboard selection changes

- **WHEN** the user selects a different keyboard
- **THEN** getkbd SHALL ask the ownership controller to release the old keyboard
  before applying the new selection and SHALL restore the old selection if that
  release fails

#### Scenario: Main-display preference changes

- **WHEN** the user changes "Switch the main display with the monitor"
- **THEN** getkbd SHALL persist the preference and apply it to subsequent
  primary-display decisions

#### Scenario: Sleep behavior changes

- **WHEN** the user selects **Keep paired**, **When other Mac is awake**, or
  **Always release**
- **THEN** getkbd SHALL persist the selection, apply it to subsequent sleep
  decisions, and start or stop local-network peer monitoring accordingly

#### Scenario: Monitor switching is set up again

- **WHEN** the user chooses to set up monitor switching again and the new setup
  completes
- **THEN** getkbd SHALL replace the stored hub group with the newly detected group

## ADDED Requirements

### Requirement: Activate peer monitoring only when opted in

The system SHALL start local-network peer discovery and advertising only when
**When other Mac is awake** is selected, and SHALL stop them immediately when
the user selects **Keep paired** or **Always release**.

#### Scenario: User stays on Keep paired or Always release

- **WHEN** **Keep paired** or **Always release** is selected at launch or after
  changing Settings
- **THEN** getkbd SHALL NOT browse or advertise on the local network and SHALL
  NOT trigger a Local Network permission prompt

#### Scenario: User selects When other Mac is awake

- **WHEN** **When other Mac is awake** is selected
- **THEN** getkbd SHALL start peer presence monitoring and begin reporting and
  tracking readiness for peers matching the configured keyboard
