# Spec Delta

## ADDED Requirements

### Requirement: Nested submenu lifecycle preserves stable polling
The application SHALL keep the redraw guard active while any top-level menu or submenu remains open, including when a submenu closes before its top-level menu.

#### Scenario: Engines submenu closes before top-level menu
- **WHEN** the Engines submenu closes while the top-level menu remains open and new metrics arrive
- **THEN** the existing menu and submenu instances are retained and the latest presentation is applied only after the top-level menu closes
