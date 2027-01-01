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
        #expect(engine.logsButton?.accessibilityLabel() == "View Logs for engine-1")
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
        let contentWidth = try #require(window.contentView?.bounds.width)
        #expect(contentWidth == 520)
        let engine = try #require(controller.sections.first { $0.kind == .engine })
        #expect(engine.container.bounds.width == contentWidth - 2 * WindowLayout.margin)
        let button = try #require(engine.logsButton)
        #expect(button.superview === engine.header)
        #expect(button.bounds.width != engine.container.bounds.width)
        #expect(abs(button.frame.maxX - engine.header.bounds.width) < 2)
        #expect(engine.heading.frame.maxX <= button.frame.minX + 1)
    }

    @Test func testResizeKeepsSectionsTopAlignedWithoutStretchingRows() throws {
        let controller = MetricsWindowController(
            windowPresentation: WindowPresentation(activate: { }, orderFront: { _ in }),
            showLogs: { _ in }
        )
        controller.show(snapshot: makeSnapshot())
        let window = try #require(controller.window)
        let scroll = try #require(window.contentView?.subviews.compactMap { $0 as? NSScrollView }.first)
        let document = try #require(scroll.documentView as? NSStackView)
        let firstSection = try #require(controller.sections.first)
        let chartHeights = controller.sections.flatMap(\.chartViews).map { $0.bounds.height }

        for size in [
            NSSize(width: 420, height: 320),
            NSSize(width: 520, height: 640),
            NSSize(width: 760, height: 900),
            NSSize(width: 420, height: 320),
        ] {
            window.setContentSize(size)
            window.contentView?.layoutSubtreeIfNeeded()
            controller.windowDidResize(Notification(name: NSWindow.didResizeNotification, object: window))

            let contentView = try #require(window.contentView)
            #expect(abs(contentView.bounds.width - size.width) < 0.5)
            #expect(abs(contentView.bounds.height - size.height) < 0.5)
            let sectionFrame = firstSection.container.convert(firstSection.container.bounds, to: contentView)
            let visualTop = contentView.bounds.height - sectionFrame.maxY
            #expect(abs(visualTop - WindowLayout.margin) < 1)
            #expect(abs(firstSection.container.bounds.width - (size.width - 2 * WindowLayout.margin)) < 1)
            #expect(controller.sections.flatMap(\.chartViews).map { $0.bounds.height } == chartHeights)
        }

        // The document grows for overflow and leaves surplus height below the
        // sections when the window is tall, rather than spreading the rows.
        window.setContentSize(NSSize(width: 520, height: 320))
        controller.windowDidResize(Notification(name: NSWindow.didResizeNotification, object: window))
        #expect(document.bounds.height > scroll.contentSize.height)
        window.setContentSize(NSSize(width: 520, height: 900))
        controller.windowDidResize(Notification(name: NSWindow.didResizeNotification, object: window))
        #expect(abs(document.bounds.height - scroll.contentSize.height) < 0.5)
        #expect(document.arrangedSubviews.last?.bounds.height ?? 0 > 0)
    }

    @Test func testPollUpdatePreservesScrolledPosition() throws {
        let controller = MetricsWindowController(
            windowPresentation: WindowPresentation(activate: { }, orderFront: { _ in }),
            showLogs: { _ in }
        )
        controller.show(snapshot: makeSnapshot(engines: (0..<5).map { index in
            makeEngineSnapshot(instanceID: "engine-\(index)", heading: "engine-\(index) — running")
        }))
        let window = try #require(controller.window)
        window.setContentSize(NSSize(width: 520, height: 320))
        controller.windowDidResize(Notification(name: NSWindow.didResizeNotification, object: window))
        let scroll = try #require(window.contentView?.subviews.compactMap { $0 as? NSScrollView }.first)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: -100))
        scroll.reflectScrolledClipView(scroll.contentView)
        #expect(abs(scroll.contentView.bounds.origin.y + 100) < 0.5)

        controller.update(snapshot: makeSnapshot(engines: (0..<5).map { index in
            makeEngineSnapshot(
                instanceID: "engine-\(index)",
                heading: "engine-\(index) — running",
                speed: Double(index + 20)
            )
        }))

        #expect(abs(scroll.contentView.bounds.origin.y + 100) < 0.5)
    }

    @Test func testLongIdentityWrapsAtMinimumWidth() throws {
        let controller = MetricsWindowController(
            windowPresentation: WindowPresentation(activate: { }, orderFront: { _ in }),
            showLogs: { _ in }
        )
        let longIdentity = "Qwen4-35B-A3B-oQ4e-mtp · Qwen4-35B-A3B-oQ4e-mtp · omlx"
        controller.show(snapshot: makeSnapshot(
            machineCharts: [],
            engines: [makeEngineSnapshot(identity: longIdentity, speed: nil, prompt: nil, metricLines: [])]
        ))
        let window = try #require(controller.window)
        window.setFrame(
            NSRect(
                x: window.frame.minX,
                y: window.frame.minY,
                width: window.minSize.width,
                height: window.minSize.height
            ),
            display: true
        )
        window.contentView?.layoutSubtreeIfNeeded()
        controller.windowDidResize(Notification(name: NSWindow.didResizeNotification, object: window))

        let engine = try #require(controller.sections.first { $0.kind == .engine })
        let identity = try #require(engine.identity)
        #expect(identity.maximumNumberOfLines == 0)
        #expect(identity.bounds.height > 16)
        #expect(identity.bounds.width <= engine.container.bounds.width + 4)
        #expect(window.contentView?.bounds.width == 420)
        #expect(try #require(window.contentView?.bounds.height) <= 320)
        let scroll = try #require(window.contentView?.subviews.compactMap { $0 as? NSScrollView }.first)
        #expect(scroll.hasHorizontalScroller == false)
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