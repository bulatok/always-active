import AppKit

/// Строка правила в меню Port Proxy: огонёк, название, статус и кнопка
/// «Открыть», которая открывает локальный адрес туннеля в браузере.
final class PortProxyMenuItemView: NSView {
    /// Минимальная ширина: в меню view растягивается по ширине пунктов.
    static let minimumWidth: CGFloat = 360

    private let dotView = NSImageView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let statusLabel = NSTextField(labelWithString: "")
    private let openButton = NSButton(title: "Открыть", target: nil, action: nil)
    private var trackingArea: NSTrackingArea?
    private var isHovered = false

    /// Клик по строке (вне кнопки) — включить/выключить туннель.
    var onActivate: (() -> Void)?
    /// Клик по кнопке «Открыть».
    var onOpen: (() -> Void)?

    init(name: String, color: NSColor, statusText: String, statusColor: NSColor) {
        super.init(frame: NSRect(x: 0, y: 0, width: Self.minimumWidth, height: 26))
        // Растягиваемся на всю ширину пункта меню.
        autoresizingMask = [.width]

        dotView.image = StatusDot.image(color: color)
        dotView.imageScaling = .scaleProportionallyDown

        nameLabel.stringValue = name
        nameLabel.font = NSFont.menuFont(ofSize: 0)
        nameLabel.textColor = .labelColor
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        statusLabel.stringValue = statusText
        statusLabel.font = NSFont.menuFont(ofSize: 0)
        statusLabel.textColor = statusColor
        statusLabel.lineBreakMode = .byClipping
        statusLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        openButton.target = self
        openButton.action = #selector(openTapped)
        openButton.bezelStyle = .rounded
        openButton.controlSize = .small
        openButton.font = NSFont.systemFont(ofSize: 11)
        openButton.focusRingType = .none
        openButton.setContentCompressionResistancePriority(.required, for: .horizontal)

        for subview in [dotView, nameLabel, statusLabel, openButton] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            addSubview(subview)
        }

        NSLayoutConstraint.activate([
            dotView.widthAnchor.constraint(equalToConstant: 16),
            dotView.heightAnchor.constraint(equalToConstant: 16),
            dotView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            dotView.centerYAnchor.constraint(equalTo: centerYAnchor),

            nameLabel.leadingAnchor.constraint(equalTo: dotView.trailingAnchor, constant: 6),
            nameLabel.centerYAnchor.constraint(equalTo: centerYAnchor),

            statusLabel.leadingAnchor.constraint(equalTo: nameLabel.trailingAnchor, constant: 10),
            statusLabel.centerYAnchor.constraint(equalTo: centerYAnchor),

            openButton.leadingAnchor.constraint(
                greaterThanOrEqualTo: statusLabel.trailingAnchor,
                constant: 12
            ),
            openButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            openButton.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Подсветка и клики

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        setHovered(true)
    }

    override func mouseExited(with event: NSEvent) {
        setHovered(false)
    }

    override func mouseUp(with event: NSEvent) {
        closeMenu()
        let action = onActivate
        DispatchQueue.main.async { action?() }
    }

    override func draw(_ dirtyRect: NSRect) {
        if highlighted {
            NSColor.selectedContentBackgroundColor.setFill()
            NSBezierPath(
                roundedRect: bounds.insetBy(dx: 8, dy: 1),
                xRadius: 5,
                yRadius: 5
            ).fill()
        }
        super.draw(dirtyRect)
    }

    private var highlighted: Bool {
        isHovered || enclosingMenuItem?.isHighlighted == true
    }

    private func setHovered(_ hovered: Bool) {
        guard hovered != isHovered else { return }
        isHovered = hovered
        nameLabel.textColor = highlighted ? .alternateSelectedControlTextColor : .labelColor
        needsDisplay = true
    }

    private func closeMenu() {
        enclosingMenuItem?.menu?.cancelTracking()
    }

    @objc private func openTapped() {
        closeMenu()
        let action = onOpen
        DispatchQueue.main.async { action?() }
    }
}
