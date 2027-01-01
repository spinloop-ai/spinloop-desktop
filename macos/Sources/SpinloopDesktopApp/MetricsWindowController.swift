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
    let header: NSStackView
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
        header: NSStackView,
        heading: NSTextField,
        identity: NSTextField?,
        uptime: NSTextField?,
        metrics: NSStackView,
        logsButton: NSButton?
    ) {
        self.kind = kind
        self.container = container
        self.header = header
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
public final class MetricsWindowController: NSObject, NSWindowDelegate {
    public static let notConnectedMessage = "Not connected to a daemon."
    public static let noRunningEnginesMessage = "No running engines."

    public private(set) var window: NSWindow?
    public private(set) var messageLabel: NSTextField?
    private(set) var sections: [MetricsWindowSectionViews] = []

    private let windowPresentation: WindowPresentation
    private let showLogs: (String) -> Void
    private var contentStack: NSStackView?
    private var sectionDividers: [NSView] = []
    private var scrollView: NSScrollView?
    private var bottomSpacerHeight: NSLayoutConstraint?
    private var renderedShape: WindowShape?
    private var isLayingOutScrollContent = false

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
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Metrics"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 420, height: 320)
        window.delegate = self

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let content = WindowLayout.verticalStack(spacing: 16)
        content.alignment = .leading
        content.edgeInsets = NSEdgeInsets(
            top: WindowLayout.margin,
            left: WindowLayout.margin,
            bottom: WindowLayout.margin,
            right: WindowLayout.margin
        )
        let message = WindowLayout.label(Self.notConnectedMessage)
        configureWrappingLabel(
            message,
            font: .systemFont(ofSize: 13),
            color: .secondaryLabelColor
        )
        message.isHidden = true
        content.addArrangedSubview(message)
        pinToContentMargins(message, to: content)
        // Surplus height belongs below the content, never between metric rows.
        // When the content is taller than the viewport, this spacer has zero
        // height and the scroll view displays the overflow.
        let bottomSpacer = NSView()
        bottomSpacer.translatesAutoresizingMaskIntoConstraints = false
        bottomSpacer.setContentHuggingPriority(.defaultLow, for: .vertical)
        bottomSpacer.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        let spacerHeight = bottomSpacer.heightAnchor.constraint(equalToConstant: 0)
        spacerHeight.isActive = true
        content.addArrangedSubview(bottomSpacer)
        scroll.documentView = content

        let contentView = window.contentView!
        contentView.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: contentView.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
            content.topAnchor.constraint(equalTo: scroll.topAnchor),
        ])

        self.window = window
        self.contentStack = content
        self.scrollView = scroll
        self.bottomSpacerHeight = spacerHeight
        self.messageLabel = message
        contentView.layoutSubtreeIfNeeded()
        updateScrollLayout()
    }

    /// Keeps the document top-aligned when it fits and lets it grow beyond the
    /// viewport when it does not. The spacer absorbs only unused height; it
    /// never distributes that height between metric rows.
    func updateScrollLayout(resettingScrollPosition: Bool = false) {
        guard !isLayingOutScrollContent,
              let contentStack,
              let scrollView,
              let bottomSpacerHeight else { return }
        isLayingOutScrollContent = true
        defer { isLayingOutScrollContent = false }
        let wasAtTop = resettingScrollPosition || scrollView.contentView.bounds.origin.y >= -0.5

        bottomSpacerHeight.constant = 0
        contentStack.layoutSubtreeIfNeeded()
        let contentHeight = contentStack.fittingSize.height
        let viewportHeight = scrollView.contentSize.height
        bottomSpacerHeight.constant = max(0, viewportHeight - contentHeight)
        contentStack.layoutSubtreeIfNeeded()
        if wasAtTop {
            scrollView.contentView.scroll(to: .zero)
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
    }

    public func windowDidResize(_ notification: Notification) {
        updateScrollLayout(resettingScrollPosition: true)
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
        updateScrollLayout()
    }

    private func rebuild(to snapshot: MetricsWindowSnapshot, engines: [EngineMenuSnapshot]) {
        guard contentStack != nil else { return }
        for section in sections { section.container.removeFromSuperview() }
        for divider in sectionDividers { divider.removeFromSuperview() }
        sections = []
        sectionDividers = []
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
        if !sections.isEmpty {
            let divider = makeDivider()
            contentStack.insertArrangedSubview(divider, at: row)
            pinToContentMargins(divider, to: contentStack)
            contentStack.setCustomSpacing(16, after: divider)
            sectionDividers.append(divider)
            contentStack.insertArrangedSubview(section.container, at: row + 1)
        } else {
            contentStack.insertArrangedSubview(section.container, at: row)
        }
        pinToContentMargins(section.container, to: contentStack)
        contentStack.setCustomSpacing(16, after: section.container)
        sections.append(section)
        for chartRow in rows {
            let chartView = MetricChartView(
                frame: NSRect(x: 0, y: 0, width: 360, height: 64),
                row: chartRow
            )
            WindowLayout.addArrangedSubview(chartView, to: section.metrics)
            chartView.heightAnchor.constraint(equalToConstant: 64).isActive = true
            section.chartViews.append(chartView)
        }
        for line in lines {
            let lineLabel = WindowLayout.label(line)
            configureWrappingLabel(
                lineLabel,
                font: .systemFont(ofSize: 12),
                color: .secondaryLabelColor
            )
            WindowLayout.addArrangedSubview(lineLabel, to: section.metrics)
            section.metricLineLabels.append(lineLabel)
        }
    }

    private func buildSection(
        kind: MetricsWindowSectionViews.Kind,
        headingText: String,
        engine: EngineMenuSnapshot?
    ) -> MetricsWindowSectionViews {
        let container = WindowLayout.verticalStack(spacing: 12)
        container.alignment = .notAnAttribute

        let header = WindowLayout.horizontalStack(spacing: 12)
        header.alignment = .centerY
        header.distribution = .fill
        let heading = WindowLayout.sectionLabel(headingText)
        configureWrappingLabel(
            heading,
            font: kind == .machine
                ? .systemFont(ofSize: 12, weight: .semibold)
                : .systemFont(ofSize: 13, weight: .semibold),
            color: kind == .machine ? .secondaryLabelColor : .labelColor
        )
        header.addArrangedSubview(heading)

        var logsButton: NSButton?
        if let engine, let actionID = engine.actionID, !actionID.isEmpty {
            let button = NSButton(frame: .zero)
            button.title = "View Logs…"
            button.bezelStyle = .rounded
            button.target = self
            button.action = #selector(logsButtonPressed(_:))
            button.refusesFirstResponder = false
            button.identifier = NSUserInterfaceItemIdentifier(actionID)
            button.setAccessibilityLabel("View Logs for \(actionID)")
            button.setAccessibilityHelp("Opens the logs window for \(actionID)")
            button.toolTip = "Open logs for \(actionID)"
            button.translatesAutoresizingMaskIntoConstraints = false
            button.setContentHuggingPriority(.required, for: .horizontal)
            button.setContentHuggingPriority(.required, for: .vertical)
            header.addArrangedSubview(button)
            logsButton = button
        }
        WindowLayout.addArrangedSubview(header, to: container)
        container.setCustomSpacing(10, after: header)
        header.setAccessibilityChildrenInNavigationOrder(
            [heading] + (logsButton.map { [$0] } ?? [])
        )

        var identity: NSTextField?
        var uptime: NSTextField?
        if engine != nil {
            let metadata = WindowLayout.verticalStack(spacing: 4)
            metadata.alignment = .notAnAttribute
            let identityLabel = WindowLayout.label("")
            let uptimeLabel = WindowLayout.label("")
            for label in [identityLabel, uptimeLabel] {
                configureWrappingLabel(
                    label,
                    font: .systemFont(ofSize: 12),
                    color: .secondaryLabelColor
                )
            }
            WindowLayout.addArrangedSubview(identityLabel, to: metadata)
            WindowLayout.addArrangedSubview(uptimeLabel, to: metadata)
            WindowLayout.addArrangedSubview(metadata, to: container)
            container.setCustomSpacing(14, after: metadata)
            identity = identityLabel
            uptime = uptimeLabel
        }

        let metrics = WindowLayout.verticalStack(spacing: 14)
        metrics.alignment = .notAnAttribute
        WindowLayout.addArrangedSubview(metrics, to: container)
        return MetricsWindowSectionViews(
            kind: kind,
            container: container,
            header: header,
            heading: heading,
            identity: identity,
            uptime: uptime,
            metrics: metrics,
            logsButton: logsButton
        )
    }

    private func configureWrappingLabel(
        _ label: NSTextField,
        font: NSFont,
        color: NSColor
    ) {
        label.font = font
        label.textColor = color
        label.maximumNumberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        label.usesSingleLineMode = false
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.setContentHuggingPriority(.required, for: .vertical)
        label.setContentCompressionResistancePriority(.required, for: .vertical)
    }

    private func pinToContentMargins(_ view: NSView, to stack: NSStackView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: stack.leadingAnchor, constant: WindowLayout.margin),
            view.trailingAnchor.constraint(equalTo: stack.trailingAnchor, constant: -WindowLayout.margin),
        ])
    }

    private func makeDivider() -> NSView {
        let divider = MetricsSeparatorView()
        divider.translatesAutoresizingMaskIntoConstraints = false
        divider.heightAnchor.constraint(equalToConstant: 1).isActive = true
        divider.setAccessibilityElement(false)
        return divider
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
            order.append(section.header)
            if let identity = section.identity { order.append(identity) }
            if let uptime = section.uptime { order.append(uptime) }
            order.append(section.metrics)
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