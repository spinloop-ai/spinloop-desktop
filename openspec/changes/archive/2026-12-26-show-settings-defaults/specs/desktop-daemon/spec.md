# Spec Delta

## ADDED Requirements

### Requirement: Settings displays defaults for unset fields
The Settings window SHALL show the effective default for an unset non-credential connection field as placeholder text without changing the field's value or persisting it as an explicit override.

#### Scenario: Resolved path defaults
- **WHEN** no explicit app value is set for the configuration directory or socket path
- **THEN** the fields show the resolved configuration directory and derived `<resolved-config-dir>/daemon/spinloop.sock` as placeholders, while their actual values remain empty

#### Scenario: CLI and daemon URL defaults
- **WHEN** no explicit CLI path or daemon URL is set
- **THEN** the CLI field shows the discovered executable path when available and the daemon URL field shows the UDS default without inventing a TCP URL
- **AND** no placeholder value is invented when CLI discovery finds no executable

#### Scenario: Saving untouched fields preserves discovery
- **WHEN** the user saves without editing an unset field
- **THEN** the displayed default is not persisted and existing environment, discovery, and home-directory fallback behaviour remains in effect

#### Scenario: Explicit edit replaces placeholder
- **WHEN** the user enters a non-credential setting
- **THEN** the entered value replaces the placeholder and is validated and saved using the existing rules
