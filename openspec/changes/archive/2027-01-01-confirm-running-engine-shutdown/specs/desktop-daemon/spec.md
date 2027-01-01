# Spec Delta

## ADDED Requirements

### Requirement: Running-engine shutdown confirmation
When a ping-verified daemon reports at least one running engine, choosing **Quit Spinloop Desktop** SHALL present a confirmation before application termination. Cancelling SHALL NOT terminate the app, stop polling, or signal a process. Quitting with no running engines SHALL NOT require this additional confirmation. **Stop Spinloop** SHALL retain its existing explicit confirmation. Confirmed shutdown SHALL preserve app-owned process ownership and SHALL NOT issue an engine stop-all request.

#### Scenario: Cancel Quit with running engines
- **WHEN** the user chooses **Quit Spinloop Desktop** while the connected daemon reports running engines and cancels the confirmation
- **THEN** the app and its polling continue and no process is signaled

#### Scenario: Confirm Quit with running engines
- **WHEN** the user confirms **Quit Spinloop Desktop** while engines are running
- **THEN** the existing application termination and app-owned child cleanup runs
- **AND** no engine stop-all request is issued and no existing or remote daemon is signaled

#### Scenario: Quit without running engines
- **WHEN** the user chooses **Quit Spinloop Desktop** and the connected daemon reports no running engines
- **THEN** no additional running-engine confirmation is shown and termination proceeds

#### Scenario: Stop Spinloop with running engines
- **WHEN** the user chooses **Stop Spinloop** while engines are running
- **THEN** the existing confirmation is shown and cancelling it sends no process signal
