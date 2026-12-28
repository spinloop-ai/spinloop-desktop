# Spec Delta

## ADDED Requirements

### Requirement: Percentage resource gauges use Spinloop thresholds
CPU, memory, and GPU resource gauges SHALL use green below 80%, yellow from 80% through 90%, and red above 90%, matching Spinloop dashboard and metrics gauges.

#### Scenario: Gauge below the warning threshold
- **WHEN** a percentage resource gauge has a current value below 80%
- **THEN** its filled portion is green

#### Scenario: Gauge warning boundary
- **WHEN** a percentage resource gauge has a current value of 80% or 90%
- **THEN** its filled portion is yellow

#### Scenario: Gauge above the critical threshold
- **WHEN** a percentage resource gauge has a current value above 90%
- **THEN** its filled portion is red

### Requirement: Resource sparkline points use Spinloop thresholds
Each available CPU, memory, or GPU resource sparkline sample SHALL be coloured from its own value: yellow from 80% through 90%, red above 90%, and the existing neutral chart colour below 80%. Missing samples SHALL remain gaps.

#### Scenario: Historical resource pressure keeps its colour
- **WHEN** a resource sparkline contains samples below 80%, from 80% through 90%, and above 90%
- **THEN** each sample uses its own neutral, yellow, or red colour regardless of position in the series

#### Scenario: Missing resource samples remain gaps
- **WHEN** a resource sparkline contains a missing sample between coloured samples
- **THEN** the missing sample is not drawn as zero or given a threshold colour

### Requirement: Non-utilisation trends remain neutral
Generation-speed and prompt-progress chart elements SHALL retain their existing neutral colour rather than using utilisation threshold colours.

#### Scenario: Speed and prompt values exceed utilisation thresholds
- **WHEN** a speed or prompt chart contains values above 90% of its drawing scale
- **THEN** its gauge and sparkline remain neutral instead of becoming yellow or red
