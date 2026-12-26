# Tasks

## 1. Shared default resolution

- [x] 1.1 Add Core settings-default resolution using the existing connection and CLI discovery rules, and verify unit tests cover configuration/socket/URL precedence and unavailable CLI discovery
- [x] 1.2 Route daemon launch through the shared CLI discovery and verify the existing daemon process tests still pass

## 2. Settings display and documentation

- [x] 2.1 Populate placeholder text only for unset Settings fields while leaving field values empty, and verify app tests confirm untouched saves do not persist defaults
- [x] 2.2 Preserve explicit-value editing and validation and verify tests cover explicit values replacing placeholders
- [x] 2.3 Document the placeholder defaults in `macos/README.md` and verify the documented behaviour matches the implementation

## 3. Integration verification

- [x] 3.1 Run the Swift tests, contract tests, strict OpenSpec validation, and app packaging checks and verify they all pass

## Workflow follow-up

- Archive the approved change and sync the main `desktop-daemon` spec before merging.
