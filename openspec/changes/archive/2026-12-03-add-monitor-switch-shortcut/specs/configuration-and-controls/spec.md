## ADDED Requirements

### Requirement: Configure a system-wide monitor switch shortcut

Settings SHALL let users record, replace, and clear a shortcut for Switch Monitor to Other Mac. Each Mac SHALL save its own binding and start with no binding. Recording SHALL support unmodified function keys and key combinations macOS can register.

#### Scenario: Record or replace a shortcut

- **WHEN** the user records F19 on its own or a supported key combination
- **THEN** Settings SHALL show the new binding and restore it on the next launch
- **AND** any previous binding SHALL stop triggering the action

#### Scenario: The shortcut cannot be registered

- **WHEN** macOS rejects the recorded shortcut
- **THEN** Settings SHALL show the failure and keep any previous binding

#### Scenario: Clear the shortcut

- **WHEN** the user clears the shortcut
- **THEN** the shortcut SHALL stop triggering the action and remain unset on the next launch

### Requirement: Switch the monitor from any foreground app

The configured shortcut SHALL invoke Switch Monitor to Other Mac when that action is available, including while another app is in the foreground. It SHALL send at most one switch request per physical key press.

#### Scenario: Shortcut pressed in another app

- **WHEN** another app is in the foreground and the user presses the configured shortcut on the Mac showing the shared monitor
- **THEN** getkbd SHALL run Switch Monitor to Other Mac if the menu offers that action

#### Scenario: Switch to the other Mac is unavailable

- **WHEN** the shortcut is pressed and the menu does not offer Switch Monitor to Other Mac
- **THEN** getkbd SHALL leave the monitor input unchanged
