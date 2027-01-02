# Spec Delta

## ADDED Requirements

### Requirement: Sparklines use a fixed sample interval
Sparkline samples SHALL draw at a fixed horizontal interval instead of stretched across the chart width. The 60 most recent samples span the full width with the newest sample at the right edge, and samples beyond that SHALL scroll off the left edge. The interval SHALL be the same in the **Engines** submenu and the **Metrics** window, and missing samples SHALL remain gaps at their interval positions.

#### Scenario: Short history does not stretch
- **WHEN** a sparkline has fewer retained samples than the 60-sample capacity
- **THEN** adjacent samples sit at the same interval a full-width chart uses
- **AND** the line is anchored at the right edge with the remaining width empty

#### Scenario: Full-width history spans the chart
- **WHEN** a sparkline has 60 or more retained samples
- **THEN** the 60 most recent samples span the full chart width with the newest sample at the right edge

#### Scenario: History beyond the capacity scrolls
- **WHEN** a sparkline has more than 60 retained samples and a newer sample arrives
- **THEN** only the 60 most recent samples draw and the oldest samples drop off the left edge

#### Scenario: Gaps keep their interval positions
- **WHEN** a retained sample within the drawn window is missing
- **THEN** the line breaks at that sample's fixed-interval position instead of closing the gap or drawing zero