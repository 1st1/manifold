import AppKit

/// Track pointer movement without taking keyboard focus from the popup's editor or parent window.
open class PopupResultsTable: NSTableView {
    public var onHoverRow: ((Int) -> Void)?
    private var hoverArea: NSTrackingArea?

    public override var acceptsFirstResponder: Bool { false }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInActiveApp, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }

    public override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let index = row(at: point)
        if visibleRect.contains(point), index >= 0, index != selectedRow { onHoverRow?(index) }
        super.mouseMoved(with: event)
    }
}

/// A popup row with an icon, title, and detail line, plus optional remove and shortcut accessories.
public final class PopupResultCell: NSTableCellView {
    public let icon = NSImageView()
    public let title = NSTextField(labelWithString: "")
    public let detail = NSTextField(labelWithString: "")
    public let remove = NSButton()
    public let shortcut = NSTextField(labelWithString: "")
    public var hasFavicon = false
    public var titleMatches: [NSRange] = []
    public var detailMatches: [NSRange] = []

    /// Fills and lays out the icon, title, and detail. A trailing `accessory`
    /// must already be a subview; the title and detail end before it.
    public func configure(image: NSImage?, hasFavicon: Bool, title titleText: String, detail detailText: String,
                   before accessory: NSView? = nil) {
        self.hasFavicon = hasFavicon
        icon.image = image
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.wantsLayer = true
        icon.layer?.cornerRadius = 2
        icon.layer?.masksToBounds = true
        title.stringValue = titleText
        title.font = .systemFont(ofSize: 14)
        title.lineBreakMode = .byTruncatingTail
        title.maximumNumberOfLines = 1
        detail.stringValue = detailText
        detail.font = .systemFont(ofSize: 11)
        detail.lineBreakMode = .byTruncatingMiddle
        detail.maximumNumberOfLines = 1
        for child in [icon, title, detail] as [NSView] {
            child.translatesAutoresizingMaskIntoConstraints = false
            addSubview(child)
        }
        let textBlock = NSLayoutGuide()
        addLayoutGuide(textBlock)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 16),
            icon.heightAnchor.constraint(equalToConstant: 16),
            title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            accessory.map { title.trailingAnchor.constraint(equalTo: $0.leadingAnchor, constant: -8) }
                ?? title.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            textBlock.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            textBlock.trailingAnchor.constraint(equalTo: title.trailingAnchor),
            textBlock.centerYAnchor.constraint(equalTo: centerYAnchor),
            title.topAnchor.constraint(equalTo: textBlock.topAnchor),
            detail.bottomAnchor.constraint(equalTo: textBlock.bottomAnchor),
            detail.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            detail.trailingAnchor.constraint(equalTo: title.trailingAnchor),
            detail.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2)
        ])
        textField = title
    }

    public func setSelected(_ selected: Bool) {
        title.textColor = selected ? .alternateSelectedControlTextColor : .labelColor
        let secondary = selected ? NSColor.alternateSelectedControlTextColor : .secondaryLabelColor
        detail.textColor = secondary
        shortcut.textColor = secondary
        icon.contentTintColor = hasFavicon ? nil : secondary
        remove.contentTintColor = secondary
        highlight(title, ranges: titleMatches, color: title.textColor ?? .labelColor, selected: selected)
        highlight(detail, ranges: detailMatches, color: secondary, selected: selected)
    }

    private func highlight(_ field: NSTextField, ranges: [NSRange], color: NSColor, selected: Bool) {
        let font = NSFont.systemFont(ofSize: field === title ? 14 : 11)
        let baseColor = selected && (!titleMatches.isEmpty || !detailMatches.isEmpty) ? color.withAlphaComponent(0.8) : color
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = field.lineBreakMode
        let value = NSMutableAttributedString(string: field.stringValue, attributes: [.font: font, .foregroundColor: baseColor, .paragraphStyle: paragraph])
        for range in ranges where NSMaxRange(range) <= value.length {
            value.addAttributes([.font: NSFont.systemFont(ofSize: font.pointSize, weight: .bold),
                                 .foregroundColor: selected ? color : NSColor.controlAccentColor], range: range)
        }
        field.attributedStringValue = value
    }
}

/// Draws the rounded selection highlight and keeps its cell's colors in sync with selection.
public final class PopupResultRow: NSTableRowView {
    public override var isSelected: Bool {
        didSet {
            needsDisplay = true
            for case let cell as PopupResultCell in subviews { cell.setSelected(isSelected) }
        }
    }

    public override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        (subview as? PopupResultCell)?.setSelected(isSelected)
    }

    public override var interiorBackgroundStyle: NSView.BackgroundStyle { isSelected ? .emphasized : .normal }

    public override func drawSelection(in dirtyRect: NSRect) {
        NSColor.selectedContentBackgroundColor.setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 0, dy: 2), xRadius: 12, yRadius: 12).fill()
    }
}
