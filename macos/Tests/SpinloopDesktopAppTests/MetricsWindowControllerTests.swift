import AppKit
import Foundation
import Testing
@testable import SpinloopDesktopApp
@testable import SpinloopDesktopCore

private func makeEngineSnapshot(
    instanceID: String = "engine-1",
    heading: String = "engine-1 — running",
    identity: String = "qwen3 · llamacpp",
    uptime: String = "2m 03s",
    speed: Double? = 12.5,
    prompt: Double? = 40,
    metricLines: [String] = ["ETA: 1m 00s"]
) -> EngineMenuSnapshot {
    var charts: [MetricChartRow] = []
    if let speed {
        charts.append(MetricChartRow(
            label: "Speed",
            current: speed,
            currentText: String(format: "%.1f tokens/s", speed),
            samples: [speed, nil],
            maximum: 25,
            unit: .tokensPerSecond
        ))
    }
    if let prompt {
        charts.append(MetricChartRow(
            label: "Prompt",
            current: prompt,
            currentText: String(format: "%.0f%%", prompt),
            samples: [prompt],
            maximum: 100,
            unit: .percent
        ))
    }
    return EngineMenuSnapshot(
        instanceID: instanceID,
        heading: heading,
        identity: identity,
        uptime: uptime,
        charts: charts,
        metricLines: metricLines,
        actionID: instanceID,
        harnessLaunchable: false
    )
}

private func makeMachineRow(label: String, current: Double) -> MetricChartRow {
    MetricChartRow(
        label: label,
        current: current,
        currentText: String(format: "%.0f%%", current),
        samples: [current],
        maximum: 100,
        unit: .percent
    )
}

private func makeSnapshot(
    isDaemonConnected: Bool = true,
    machineCharts: [MetricChartRow] = [
        makeMachineRow(label: "CPU", current: 28),
        makeMachineRow(label: "Memory", current: 51)
    ],
    engines: [EngineMenuSnapshot] = [makeEngineSnapshot()]
) -> MetricsWindowSnapshot {
    MetricsWindowSnapshot(
        isDaemonConnected: isDaemonConnected,
        machineCharts: machineCharts,
        engines: engines
    )
}

@Suite(.serialized)
@MainActor
struct MetricsWindowControllerTests {
    @Test func testShowPresentsWindowWithMachineAndEngineSections() throws {
        var presentedWindows: [NSWindow] = []
        var logsRequests: [String] = []
        let controller = MetricsWindowController(
            windowPresentation: WindowPresentation(
                activate: { },
                orderFront: { presentedWindows.append($0) }
            ),
            showLogs: { logsRequests.append($0) }
        )

        controller.show(snapshot: makeSnapshot())

        let window = try #require(controller.window)
        #expect(presentedWindows.count == 1)
        #expect(presentedWindows[0] === window)
        #expect(window.title == "Metrics")
        #expect(controller.messageLabel?.isHidden == true)
        let machine = try #require(controller.sections.first { $0.kind == .machine })
        #expect(machine.heading.stringValue == "Machine")
        #expect(machine.chartViews.map(\.row.label) == ["CPU", "Memory"])
        #expect(machine.logsButton == nil)
        let engine = try #require(controller.sections.first { $0.kind == .engine })
        #expect(engine.heading.stringValue == "engine-1 — running")
        #expect(engine.identity?.stringValue == "Identity: qwen3 · llamacpp")
        #expect(engine.uptime?.stringValue == "Uptime: 2m 03s")
        #expect(engine.chartViews.map(\.row.label) == ["Speed", "Prompt"])
        #expect(engine.metricLineLabels.map(\.stringValue) == ["ETA: 1m 00s"])
        #expect(engine.logsButton?.isEnabled == true)
        #expect(engine.logsButton?.identifier?.rawValue == "engine-1")
        #expect(logsRequests.isEmpty)
    }

    @Test func testShowReusesTheSameWindow() throws {
        var presentedWindows: [NSWindow] = []
        let controller = MetricsWindowController(
            windowPresentation: WindowPresentation(
                activate: { },
                orderFront: { presentedWindows.append($0) }
            ),
            showLogs: { _ in }
        )
        controller.show(snapshot: makeSnapshot())
        let window = try #require(controller.window)

        controller.show(snapshot: makeSnapshot(engines: [
            makeEngineSnapshot(instanceID: "engine-2", heading: "engine-2 — running")
        ]))

        #expect(controller.window === window)
        #expect(presentedWindows.count == 2)
        #expect(presentedWindows[1] === window)
        #expect(controller.sections.first { $0.kind == .engine }?.heading.stringValue == "engine-2 — running")
    }

    @Test func testUpdateReplacesValuesInPlace() throws {
        var presentedWindows: [NSWindow] = []
        let controller = MetricsWindowController(
            windowPresentation: WindowPresentation(
                activate: { },
                orderFront: { presentedWindows.append($0) }
            ),
            showLogs: { _ in }
        )
        controller.show(snapshot: makeSnapshot())
        let window = try #require(controller.window)
        let machineSection = try #require(controller.sections.first { $0.kind == .machine })
        let engineSection = try #require(controller.sections.first { $0.kind == .engine })
        let firstMachineChart = try #require(machineSection.chartViews.first)
        let firstChart = try #require(engineSection.chartViews.first)

        controller.update(snapshot: makeSnapshot(
            machineCharts: [
                makeMachineRow(label: "CPU", current: 60),
                makeMachineRow(label: "Memory", current: 70)
            ],
            engines: [makeEngineSnapshot(
                uptime: "5m 00s",
                speed: 20,
                prompt: 80,
                metricLines: ["ETA: 2m 00s"]
            )]
        ))

        #expect(controller.window === window)
        #expect(presentedWindows.count == 1)
        #expect(machineSection.chartViews.first === firstMachineChart)
        #expect(machineSection.chartViews.first?.row.current == 60)
        #expect(engineSection.chartViews.first === firstChart)
        #expect(engineSection.chartViews.first?.row.current == 20)
        #expect(engineSection.chartViews.last?.row.current == 80)
        #expect(engineSection.uptime?.stringValue == "Uptime: 5m 00s")
        #expect(engineSection.metricLineLabels.first?.stringValue == "ETA: 2m 00s")
    }

    @Test func testRebuildsWhenSectionShapeChanges() throws {
        let controller = MetricsWindowController(
            windowPresentation: WindowPresentation(activate: { }, orderFront: { _ in }),
            showLogs: { _ in }
        )
        controller.show(snapshot: makeSnapshot())

        controller.update(snapshot: makeSnapshot(
            machineCharts: [],
            engines: [
                makeEngineSnapshot(speed: nil, prompt: nil, metricLines: ["ETA: 10s", "Requests in flight: 1"]),
                makeEngineSnapshot(instanceID: "engine-2", heading: "engine-2 — running")
            ]
        ))

        #expect(controller.sections.count == 2)
        #expect(controller.sections.allSatisfy { $0.kind == .engine })
        #expect(controller.sections[0].chartViews.isEmpty)
        #expect(controller.sections[0].metricLineLabels.map(\.stringValue) == [
            "ETA: 10s", "Requests in flight: 1"
        ])
        #expect(controller.sections[1].heading.stringValue == "engine-2 — running")
    }

    @Test func testDisconnectedShowsNotConnectedMessageAndHidesSections() throws {
        let controller = MetricsWindowController(
            windowPresentation: WindowPresentation(activate: { }, orderFront: { _ in }),
            showLogs: { _ in }
        )
        controller.show(snapshot: makeSnapshot())

        controller.update(snapshot: makeSnapshot(isDaemonConnected: false))

        let window = try #require(controller.window)
        #expect(window.title == "Metrics")
        #expect(controller.messageLabel?.isHidden == false)
        #expect(controller.messageLabel?.stringValue == MetricsWindowController.notConnectedMessage)
        #expect(controller.sections.isEmpty)
    }

    @Test func testNoRunningEnginesShowsMessageBelowMachineCharts() throws {
        let controller = MetricsWindowController(
            windowPresentation: WindowPresentation(activate: { }, orderFront: { _ in }),
            showLogs: { _ in }
        )

        controller.show(snapshot: makeSnapshot(engines: []))

        #expect(controller.messageLabel?.isHidden == false)
        #expect(controller.messageLabel?.stringValue == MetricsWindowController.noRunningEnginesMessage)
        #expect(controller.sections.count == 1)
        #expect(controller.sections.first?.kind == .machine)
    }

    @Test func testRestoresSectionsAfterReconnection() throws {
        let controller = MetricsWindowController(
            windowPresentation: WindowPresentation(activate: { }, orderFront: { _ in }),
            showLogs: { _ in }
        )
        controller.show(snapshot: makeSnapshot())
        controller.update(snapshot: makeSnapshot(isDaemonConnected: false))

        controller.update(snapshot: makeSnapshot())

        #expect(controller.messageLabel?.isHidden == true)
        #expect(controller.sections.count == 2)
        #expect(controller.sections.first?.kind == .machine)
        #expect(controller.sections.first { $0.kind == .engine }?.heading.stringValue == "engine-1 — running")
        #expect(controller.sections.first { $0.kind == .engine }?.logsButton?.isEnabled == true)
    }

    @Test func testEachEngineLogsButtonRequestsItsOwnLogs() throws {
        var logsRequests: [String] = []
        let controller = MetricsWindowController(
            windowPresentation: WindowPresentation(activate: { }, orderFront: { _ in }),
            showLogs: { logsRequests.append($0) }
        )
        controller.show(snapshot: makeSnapshot(engines: [
            makeEngineSnapshot(),
            makeEngineSnapshot(instanceID: "engine-2", heading: "engine-2 — running")
        ]))

        for section in controller.sections.compactMap({ $0.logsButton }) {
            let action = try #require(section.action)
            NSApplication.shared.sendAction(action, to: section.target, from: section)
        }

        #expect(logsRequests == ["engine-1", "engine-2"])
    }

    @Test func testWindowContentFillsWindowWidth() throws {
        let controller = MetricsWindowController(
            windowPresentation: WindowPresentation(activate: { }, orderFront: { _ in }),
            showLogs: { _ in }
        )
        controller.show(snapshot: makeSnapshot())

        let window = try #require(controller.window)
        window.contentView?.layoutSubtreeIfNeeded()

        // The content view must keep the window's width; a collapsing width
        // chain (for example a control forced to stretch against its own
        // content-hugging priority) shrinks it to the control's intrinsic size.
        #expect(window.contentView?.bounds.width == 480)
        let engine = try #require(controller.sections.first { $0.kind == .engine })
        #expect(engine.container.bounds.width == 432)
        #expect(engine.logsButton?.bounds.width != 432)
    }

    @Test func testUpdateBeforeWindowExistsIsIgnored() {
        let controller = MetricsWindowController(
            windowPresentation: WindowPresentation(activate: { }, orderFront: { _ in }),
            showLogs: { _ in }
        )

        controller.update(snapshot: makeSnapshot())

        #expect(controller.window == nil)
    }
}