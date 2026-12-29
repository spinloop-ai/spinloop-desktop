import AppKit

/// Shared AppKit layout primitives for the native Settings and About windows.
enum WindowLayout {
    static let margin: CGFloat = 24
    static let rowSpacing: CGFloat = 12

    static func announce(_ message: String) {
        _ = deliverAnnouncement(message)
    }

    @discardableResult
    static func deliverAnnouncement(_ message: String) -> Bool {
        let application = NSApplication.shared
        guard application.isActive else { return false }
        NSAccessibility.post(
            element: application,
            notification: .announcementRequested,
            userInfo: [
                .announcement: message,
                .priority: NSNumber(value: NSAccessibilityPriorityLevel.medium.rawValue)
            ]
        )
        return true
    }

    static func label(
        _ text: String,
        font: NSFont = .systemFont(ofSize: 13),
        alignment: NSTextAlignment = .left
    ) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = font
        label.alignment = alignment
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }

    static func sectionLabel(_ text: String) -> NSTextField {
        let label = Self.label(text, font: .boldSystemFont(ofSize: 13))
        label.setContentHuggingPriority(.required, for: .vertical)
        return label
    }

    static func row(labelText: String, control: NSControl, labelWidth: CGFloat) -> NSStackView {
        let label = Self.label(labelText, alignment: .right)
        label.widthAnchor.constraint(equalToConstant: labelWidth).isActive = true
        label.setContentHuggingPriority(.required, for: .horizontal)
        if control.accessibilityLabel() == nil {
            control.setAccessibilityLabel(labelText)
        }
        control.setAccessibilityLabelUIElements([label])
        label.setAccessibilityServesAsTitleForUIElements([control])
        control.translatesAutoresizingMaskIntoConstraints = false
        control.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let row = Self.horizontalStack()
        row.addArrangedSubview(label)
        row.addArrangedSubview(control)
        row.setContentHuggingPriority(.required, for: .vertical)
        return row
    }

    static func verticalStack(spacing: CGFloat = rowSpacing) -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .notAnAttribute
        stack.distribution = .fill
        stack.spacing = spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.setContentHuggingPriority(.required, for: .vertical)
        return stack
    }

    static func addArrangedSubview(_ view: NSView, to stack: NSStackView) {
        stack.addArrangedSubview(view)
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: stack.trailingAnchor)
        ])
    }

    static func horizontalStack(spacing: CGFloat = rowSpacing) -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.distribution = .fill
        stack.spacing = spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.setContentHuggingPriority(.required, for: .vertical)
        return stack
    }

    static func pinAllEdges(_ view: NSView, to superview: NSView, margin: CGFloat = 0) {
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: superview.leadingAnchor, constant: margin),
            view.trailingAnchor.constraint(equalTo: superview.trailingAnchor, constant: -margin),
            view.topAnchor.constraint(equalTo: superview.topAnchor, constant: margin),
            view.bottomAnchor.constraint(equalTo: superview.bottomAnchor, constant: -margin)
        ])
    }

    static func pinTopLeadingTrailing(_ view: NSView, to superview: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: superview.leadingAnchor, constant: margin),
            view.trailingAnchor.constraint(equalTo: superview.trailingAnchor, constant: -margin),
            view.topAnchor.constraint(equalTo: superview.topAnchor, constant: margin)
        ])
    }

    static func pinBottomLeadingTrailing(_ view: NSView, to superview: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: superview.leadingAnchor, constant: margin),
            view.trailingAnchor.constraint(equalTo: superview.trailingAnchor, constant: -margin),
            view.bottomAnchor.constraint(equalTo: superview.bottomAnchor, constant: -margin)
        ])
    }
}
