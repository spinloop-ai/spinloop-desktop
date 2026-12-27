# Tasks

## 1. Stable menu refresh

- [ ] 1.1 Add snapshot-aware menu rendering and open-menu/open-submenu redraw deferral without changing daemon polling or request behaviour; verify tests prove an unchanged poll retains menu/submenu instances and changed data does not tear down an open submenu
- [ ] 1.2 Ensure pending changed state is rendered after the menu closes and that explicit actions use the same guarded rendering path; verify closed-menu updates and close-time flushing

## 2. Foreground native windows

- [ ] 2.1 Add shared application activation and window front/key presentation, use it for Settings and Logs, and preserve reusable window instances; verify tests cover activation before ordering, reopening an existing window, and the injected test seam
- [ ] 2.2 Document the shared presentation contract for the separately maintained About controller without merging or editing that branch; verify the documentation and tests make the integration expectation explicit

## 3. Verification and documentation

- [ ] 3.1 Update `macos/README.md` with stable polling/menu behaviour and foreground window behaviour; verify the documentation matches the requirements
- [ ] 3.2 Run the full Swift test suite, strict OpenSpec validation, and app packaging/bundle checks; verify all pass

## Workflow follow-up

- Apply this change explicitly after proposal review; archive and pull-request workflows remain separate.
