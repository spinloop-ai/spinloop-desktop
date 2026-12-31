import AppKit
import SpinloopDesktopCore

/// The computed presentation of the metrics window: machine chart rows plus
/// one `EngineMenuSnapshot` per running engine, built by the menu controller
/// from the same values the **Engines** submenu sections use.
struct MetricsWindowSnapshot: Equatable {
    let isDaemonConnected: Bool
    let machineCharts: [MetricChartRow]
    let engines: [EngineMenuSnapshot]
}

/// The views of one window section, kept so later snapshots can update them
/// in place instead of rebuilding.
final class MetricsWindowSectionViews: NSObject {
    enum Kind {
        case machine
        case engine
    }

    let kind: Kind
    let container: NSStackView
    let heading: NSTextField
    let identity: NSTextField?
    let uptime: NSTextField?
    let metrics: NSStackView
    let logsButton: NSButton?
    var chartViews: [MetricChartView] = []
    var metricLineLabels: [NSTextField] = []

    init(
        kind: Kind,
        container: NSStackView,
        heading: NSTextField,
        identity: NSTextField?,
        uptime: NSTextField?,
        metrics: NSStackView,
        logsButton: NSButton?
    ) {
        self.kind = kind
        self.container = container
        self.heading = heading
        self.identity = identity
        self.uptime = uptime
        self.metrics = metrics
        self.logsButton = logsButton
        super.init()
    }
}

/// Owns the single reusable metrics window. The window is populated only from
/// snapshots computed by the menu controller; it performs no daemon requests
/// of its own.
@MainActor
public final class MetricsWindowController: NSObject {
    public static let notConnectedMessage = "Not connected to a daemon."
    public static let noRunningEnginesMessage = "No running engines."

    public private(set) var window: NSWindow?
    public private(set) var messageLabel: NSTextField?
    private(set) var sections: [MetricsWindowSectionViews] = []

    private let windowPresentation: WindowPresentation
    private let showLogs: (String) -> Void
    private var contentStack: NSStackView?
    private var renderedShape: WindowShape?

    public init(
        windowPresentation: WindowPresentation? = nil,
        showLogs: @escaping (String) -> Void
    ) {
        self.windowPresentation = windowPresentation ?? WindowPresentation()
        self.showLogs = showLogs
        super.init()
    }

    /// Opens the window and renders the snapshot. Presenting the window again
    /// brings the same window forward rather than creating a duplicate.
    func show(snapshot: MetricsWindowSnapshot) {
        let isVisible = window?.isVisible == true
        ensureWindow()
        render(snapshot: snapshot)
        if let window {
            windowPresentation.present(window)
            if !isVisible, let button = firstLogsButton() {
                window.makeFirstResponder(button)
            }
        }
    }

    /// Replaces the rendered content in place. Does nothing before the window
    /// exists.
    func update(snapshot: MetricsWindowSnapshot) {
        guard window != nil else { return }
        render(snapshot: snapshot)
    }

    private struct WindowShape: Equatable {
        let message: String?
        let machineChartLabels: [String]?
        let engineShapes: [EngineShape]
    }

    private struct EngineShape: Equatable {
        let chartLabels: [String]
        let lineCount: Int
    }

    private func ensureWindow() {
        guard window == nil else { return }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 520),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Metrics"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 420, height: 320)

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let content = WindowLayout.verticalStack()
        let message = WindowLayout.label(Self.notConnectedMessage)
        message.textColor = .secondaryLabelColor
        message.isHidden = true
        content.addArrangedSubview(message)
        // Keeps a bottom margin below the last section when the content scrolls.
        let bottomSpacer = NSView()
        bottomSpacer.heightAnchor.constraint(equalToConstant: WindowLayout.margin).isActive = true
        WindowLayout.addArrangedSubview(bottomSpacer, to: content)
        scroll.documentView = content

        let contentView = window.contentView!
        contentView.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: contentView.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor, constant: WindowLayout.margin),
            content.trailingAnchor.constraint(equalTo: scroll.contentView.trailingAnchor, constant: -WindowLayout.margin),
            content.topAnchor.constraint(equalTo: scroll.contentView.topAnchor, constant: WindowLayout.margin),
        ])

        self.window = window
        self.contentStack = content
        self.messageLabel = message
        contentView.layoutSubtreeIfNeeded()
        content.layoutSubtreeIfNeeded()
    }

    private func render(snapshot: MetricsWindowSnapshot) {
        guard contentStack != nil else { return }
        // A disconnected snapshot reports nothing; the sections are hidden and
        // the not-connected message shown instead.
        let engines = snapshot.isDaemonConnected ? snapshot.engines : []
        let message: String?
        if !snapshot.isDaemonConnected {
            message = Self.notConnectedMessage
        } else if engines.isEmpty {
            message = Self.noRunningEnginesMessage
        } else {
            message = nil
        }
        let machineLabels = snapshot.isDaemonConnected && !snapshot.machineCharts.isEmpty
            ? snapshot.machineCharts.map(\.label)
            : nil
        let shape = WindowShape(
            message: message,
            machineChartLabels: machineLabels,
            engineShapes: engines.map {
                EngineShape(
                    chartLabels: $0.charts.map(\.label),
                    lineCount: $0.metricLines.count
                )
            }
        )
        if shape != renderedShape {
            rebuild(to: snapshot, engines: engines)
            renderedShape = shape
        }
        updateValues(to: snapshot, engines: engines)
        messageLabel?.stringValue = message ?? ""
        messageLabel?.isHidden = message == nil
        updateNavigationOrder()
    }

    private func rebuild(to snapshot: MetricsWindowSnapshot, engines: [EngineMenuSnapshot]) {
        guard let contentStack else { return }
        for section in sections { section.container.removeFromSuperview() }
        sections = []
        if snapshot.isDaemonConnected, !snapshot.machineCharts.isEmpty {
            let section = buildSection(kind: .machine, headingText: "Machine", engine: nil)
            insertSection(section, rows: snapshot.machineCharts, lines: [])
        }
        for engine in engines {
            let section = buildSection(kind: .engine, headingText: engine.heading, engine: engine)
            insertSection(section, rows: engine.charts, lines: engine.metricLines)
        }
    }

    private func insertSection(
        _ section: MetricsWindowSectionViews,
        rows: [MetricChartRow],
        lines: [String]
    ) {
        guard let contentStack else { return }
        let row = contentStack.arrangedSubviews.firstIndex { $0 === messageLabel } ?? contentStack.arrangedSubviews.count
        contentStack.insertArrangedSubview(section.container, at: row)
        section.container.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            section.container.leadingAnchor.constraint(equalTo: contentStack.leadingAnchor),
            section.container.trailingAnchor.constraint(equalTo: contentStack.trailingAnchor),
        ])
        contentStack.setCustomSpacing(20, after: section.container)
        sections.append(section)
        for chartRow in rows {
            let chartView = MetricChartView(
                frame: NSRect(x: 0, y: 0, width: 360, height: 54),
                row: chartRow
            )
            WindowLayout.addArrangedSubview(chartView, to: section.metrics)
            chartView.heightAnchor.constraint(equalToConstant: 54).isActive = true
            section.chartViews.append(chartView)
        }
        for line in lines {
            let lineLabel = WindowLayout.label(line)
            WindowLayout.addArrangedSubview(lineLabel, to: section.metrics)
            section.metricLineLabels.append(lineLabel)
        }
    }

    private func buildSection(
        kind: MetricsWindowSectionViews.Kind,
        headingText: String,
        engine: EngineMenuSnapshot?
    ) -> MetricsWindowSectionViews {
        let container = WindowLayout.verticalStack()
        let heading = WindowLayout.sectionLabel(headingText)
        WindowLayout.addArrangedSubview(heading, to: container)
        var identity: NSTextField?
        var uptime: NSTextField?
        if engine != nil {
            let identityLabel = WindowLayout.label("")
            let uptimeLabel = WindowLayout.label("")
            WindowLayout.addArrangedSubview(identityLabel, to: container)
            WindowLayout.addArrangedSubview(uptimeLabel, to: container)
            identity = identityLabel
            uptime = uptimeLabel
        }
        let metrics = WindowLayout.verticalStack()
        WindowLayout.addArrangedSubview(metrics, to: container)
        var logsButton: NSButton?
        if let engine, let actionID = engine.actionID, !actionID.isEmpty {
            let button = NSButton(frame: .zero)
            button.title = "View Logs…"
            button.bezelStyle = .rounded
            button.target = self
            button.action = #selector(logsButtonPressed(_:))
            button.refusesFirstResponder = false
            button.identifier = NSUserInterfaceItemIdentifier(actionID)
            button.setContentHuggingPriority(.required, for: .horizontal)
            // Only the leading edge is pinned: the button keeps its intrinsic
            // width instead of being stretched to the section's width.
            container.addArrangedSubview(button)
            button.translatesAutoresizingMaskIntoConstraints = false
            button.leadingAnchor.constraint(equalTo: container.leadingAnchor).isActive = true
            logsButton = button
        }
        return MetricsWindowSectionViews(
            kind: kind,
            container: container,
            heading: heading,
            identity: identity,
            uptime: uptime,
            metrics: metrics,
            logsButton: logsButton
        )
    }

    private func updateValues(to snapshot: MetricsWindowSnapshot, engines: [EngineMenuSnapshot]) {
        let machineSection = sections.first { $0.kind == .machine }
        if let machineSection {
            for (chartView, row) in zip(machineSection.chartViews, snapshot.machineCharts) {
                chartView.update(with: row)
            }
        }
        for (section, engine) in zip(sections.filter { $0.kind == .engine }, engines) {
            section.heading.stringValue = engine.heading
            section.identity?.stringValue = "Identity: \(engine.identity)"
            section.uptime?.stringValue = "Uptime: \(engine.uptime)"
            for (chartView, row) in zip(section.chartViews, engine.charts) {
                chartView.update(with: row)
            }
            for (lineLabel, line) in zip(section.metricLineLabels, engine.metricLines)
            where lineLabel.stringValue != line {
                lineLabel.stringValue = line
            }
        }
    }

    private func updateNavigationOrder() {
        guard let contentStack else { return }
        var order: [NSView] = []
        for section in sections {
            order.append(section.heading)
            if let identity = section.identity { order.append(identity) }
            if let uptime = section.uptime { order.append(uptime) }
            order.append(section.metrics)
            if let button = section.logsButton { order.append(button) }
        }
        if let messageLabel { order.append(messageLabel) }
        contentStack.setAccessibilityChildrenInNavigationOrder(order)
    }

    private func firstLogsButton() -> NSButton? {
        sections.compactMap(\.logsButton).first { $0.isEnabled }
    }

    @objc private func logsButtonPressed(_ sender: NSButton) {
        guard let actionID = sender.identifier?.rawValue else { return }
        showLogs(actionID)
    }
}