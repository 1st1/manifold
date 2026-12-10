import AppKit

public final class PalettePanel: NSPanel {
    public var onRecentTabShortcut: ((NSEvent) -> Bool)?
    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { false }
    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if onRecentTabShortcut?(event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }
}

/// Shared native search field, result list, keyboard hints, and panel chrome.
@MainActor public final class PaletteSurface {
    public let panel = PalettePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    public let input = NSTextField(string: "")
    public let errorLabel = NSTextField(labelWithString: "")
    public let resultsTable = PopupResultsTable()
    public let resultsScroll = NSScrollView()
    public let resultsHeight: NSLayoutConstraint
    public let resultsTop: NSLayoutConstraint

    public init(backgroundView: (@MainActor (NSView) -> NSView)? = nil) {
        let searchField = NSView()
        resultsHeight = resultsScroll.heightAnchor.constraint(equalToConstant: 0)
        resultsTop = resultsScroll.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 8)
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = true
        panel.collectionBehavior = [.fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.title = "Open Location"

        let background = NSView()
        if let backgroundView { panel.contentView = backgroundView(background) }
        else { panel.backgroundColor = .windowBackgroundColor; panel.contentView = background }

        input.font = .systemFont(ofSize: 14)
        input.placeholderAttributedString = NSAttributedString(string: "Search or enter address", attributes: [
            .foregroundColor: NSColor.placeholderTextColor, .font: NSFont.systemFont(ofSize: 14)
        ])
        input.textColor = .textColor
        input.isBordered = false
        input.drawsBackground = false
        input.focusRingType = .none
        input.lineBreakMode = .byTruncatingHead
        input.cell?.sendsActionOnEndEditing = false
        input.setAccessibilityLabel("Search or enter address")
        input.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let searchIcon = NSImageView()
        searchIcon.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
        searchIcon.contentTintColor = .secondaryLabelColor
        let row = NSStackView(views: [searchIcon, input])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        searchIcon.widthAnchor.constraint(equalToConstant: 15).isActive = true
        searchIcon.heightAnchor.constraint(equalToConstant: 15).isActive = true
        searchField.wantsLayer = true
        searchField.layer?.cornerRadius = 12
        searchField.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.09).cgColor
        searchField.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(searchField)
        searchField.addSubview(row)

        let footer = NSView()
        footer.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(footer)
        let separator = NSView()
        separator.wantsLayer = true
        separator.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.06).cgColor
        separator.translatesAutoresizingMaskIntoConstraints = false
        footer.addSubview(separator)
        let shortcuts = NSStackView(views: [shortcutHint("Navigate", key: "↑↓"),
            shortcutHint("Dismiss", key: "esc"), shortcutHint("Open", key: "↩")])
        shortcuts.orientation = .horizontal
        shortcuts.spacing = 12
        shortcuts.translatesAutoresizingMaskIntoConstraints = false
        footer.addSubview(shortcuts)
        NSLayoutConstraint.activate([
            footer.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: background.bottomAnchor),
            footer.heightAnchor.constraint(equalToConstant: 28),
            separator.leadingAnchor.constraint(equalTo: footer.leadingAnchor, constant: 1),
            separator.trailingAnchor.constraint(equalTo: footer.trailingAnchor, constant: -1),
            separator.topAnchor.constraint(equalTo: footer.topAnchor),
            separator.heightAnchor.constraint(equalToConstant: 0.5),
            shortcuts.trailingAnchor.constraint(equalTo: footer.trailingAnchor, constant: -14),
            shortcuts.centerYAnchor.constraint(equalTo: footer.centerYAnchor)
        ])

        errorLabel.font = .systemFont(ofSize: 12)
        errorLabel.textColor = .systemOrange
        errorLabel.isHidden = true
        row.translatesAutoresizingMaskIntoConstraints = false
        errorLabel.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(errorLabel)

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("suggestion"))
        resultsTable.addTableColumn(column)
        resultsTable.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        resultsTable.style = .plain
        resultsTable.headerView = nil
        resultsTable.backgroundColor = .clear
        resultsTable.rowHeight = 42
        resultsTable.intercellSpacing = .zero
        panel.acceptsMouseMovedEvents = true
        resultsTable.setAccessibilityLabel("History and address suggestions")
        resultsScroll.documentView = resultsTable
        resultsScroll.drawsBackground = false
        resultsScroll.hasVerticalScroller = true
        resultsScroll.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(resultsScroll)
        NSLayoutConstraint.activate([
            searchField.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 6),
            searchField.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -6),
            searchField.topAnchor.constraint(equalTo: background.topAnchor, constant: 6),
            searchField.heightAnchor.constraint(equalToConstant: 32),
            row.leadingAnchor.constraint(equalTo: searchField.leadingAnchor, constant: 12),
            row.trailingAnchor.constraint(equalTo: searchField.trailingAnchor, constant: -12),
            row.centerYAnchor.constraint(equalTo: searchField.centerYAnchor),
            errorLabel.leadingAnchor.constraint(equalTo: input.leadingAnchor),
            errorLabel.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 4),
            resultsScroll.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 6),
            resultsScroll.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -6),
            resultsTop,
            resultsHeight
        ])
    }

    private func shortcutHint(_ title: String, key: String) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 11)
        label.textColor = .tertiaryLabelColor
        let keycap = NSTextField(labelWithString: key)
        keycap.font = .systemFont(ofSize: 10, weight: .medium)
        keycap.textColor = .tertiaryLabelColor
        keycap.alignment = .center
        let outline = NSView()
        outline.wantsLayer = true
        outline.layer?.cornerRadius = 4
        outline.layer?.borderWidth = 1
        outline.layer?.borderColor = NSColor.white.withAlphaComponent(0.1).cgColor
        keycap.translatesAutoresizingMaskIntoConstraints = false
        outline.addSubview(keycap)
        NSLayoutConstraint.activate([
            outline.widthAnchor.constraint(equalToConstant: key == "esc" ? 28 : 24),
            outline.heightAnchor.constraint(equalToConstant: 18),
            keycap.centerXAnchor.constraint(equalTo: outline.centerXAnchor),
            keycap.centerYAnchor.constraint(equalTo: outline.centerYAnchor)
        ])
        let hint = NSStackView(views: [label, outline])
        hint.orientation = .horizontal
        hint.alignment = .centerY
        hint.spacing = 6
        return hint
    }

}
