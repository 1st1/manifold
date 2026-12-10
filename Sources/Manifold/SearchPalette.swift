import AppKit

/// One reusable command or multi-provider search presentation per window.
@MainActor public final class SearchPalette: NSObject, NSWindowDelegate, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private let surface: PaletteSurface, search = FusionSearch()
    private weak var parent: NSWindow?
    private weak var previous: NSResponder?
    private var providers: [SearchProvider] = []
    private var valid: () -> Bool = { false }
    public var isVisible: Bool { surface.panel.isVisible }
    public override convenience init() { self.init(surface: PaletteSurface()) }
    public init(surface: PaletteSurface) {
        self.surface = surface
        super.init()
        surface.panel.delegate = self
        surface.input.delegate = self; surface.input.target = self; surface.input.action = #selector(submit)
        let table = surface.resultsTable
        table.dataSource = self; table.delegate = self; table.target = self; table.action = #selector(clicked)
        table.onHoverRow = { [weak self] row in self?.search.choose(row); self?.syncSelection() }
        search.changed = { [weak self] in self?.reload() }
    }
    public func show(in window: NSWindow, title: String, providers: [SearchProvider], valid: @escaping () -> Bool = { true }) {
        dismiss()
        self.parent = window; previous = window.firstResponder; self.providers = providers; self.valid = valid
        surface.panel.appearance = window.appearance
        surface.panel.title = title; surface.input.placeholderString = title
        surface.input.setAccessibilityLabel(title); surface.resultsTable.setAccessibilityLabel(title)
        surface.input.stringValue = ""
        window.addChildWindow(surface.panel, ordered: .above)
        search.update("", providers: providers)
        surface.panel.makeKeyAndOrderFront(nil); surface.panel.makeFirstResponder(surface.input)
    }
    public func dismiss(restoringFocus: Bool = true) {
        guard let window = parent else { return }
        parent = nil; search.cancel(); providers.removeAll(); valid = { false }
        window.removeChildWindow(surface.panel); surface.panel.orderOut(nil)
        if restoringFocus { window.makeKeyAndOrderFront(nil); window.makeFirstResponder(previous) }
        previous = nil
    }
    public func windowDidResignKey(_ notification: Notification) { dismiss(restoringFocus: false) }
    public func controlTextDidChange(_ notification: Notification) { search.update(surface.input.stringValue, providers: providers) }
    public func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)): search.move(1); syncSelection()
        case #selector(NSResponder.moveUp(_:)): search.move(-1); syncSelection()
        case #selector(NSResponder.cancelOperation(_:)): dismiss()
        case #selector(NSResponder.insertNewline(_:)): submit()
        default: return false
        }
        return true
    }
    @objc private func submit() {
        guard valid() else { dismiss(); return }
        guard let hit = search.results.first(where: { $0.id == search.selection && $0.enabled }) else { return }
        dismiss(); hit.perform()
    }
    @objc private func clicked() {
        let i = surface.resultsTable.clickedRow
        guard search.results.indices.contains(i), search.results[i].enabled else { return }
        search.choose(i); submit()
    }
    private func syncSelection() {
        guard let i = search.results.firstIndex(where: { $0.id == search.selection }) else { surface.resultsTable.deselectAll(nil); return }
        surface.resultsTable.selectRowIndexes(IndexSet(integer: i), byExtendingSelection: false)
        surface.resultsTable.scrollRowToVisible(i)
    }
    private func reload() {
        guard let window = parent else { return }
        let empty = search.results.isEmpty, bounds = window.frame
        surface.errorLabel.isHidden = !empty
        surface.errorLabel.stringValue = search.pending ? "Searching…" : "No results"
        let extra: CGFloat = empty ? 20 : 0
        surface.resultsTop.constant = 8 + extra
        let height = min(CGFloat(search.results.count) * 42, max(0, (window.screen?.visibleFrame.height ?? bounds.height)/2-80))
        surface.resultsHeight.constant = height; surface.resultsScroll.isHidden = empty
        let width = min(480, max(120, bounds.width-32)), total = 80 + height + extra
        surface.panel.setFrame(NSRect(x: bounds.midX-width/2, y: bounds.maxY-64-total, width: width, height: total), display: true)
        surface.resultsTable.reloadData(); syncSelection()
    }
    public func numberOfRows(in tableView: NSTableView) -> Int { search.results.count }
    public func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { search.results.indices.contains(row) && search.results[row].enabled }
    public func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { PopupResultRow() }
    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let hit = search.results[row], cell = PopupResultCell()
        cell.shortcut.stringValue = hit.shortcut; cell.shortcut.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(cell.shortcut)
        cell.configure(image: NSImage(systemSymbolName: hit.symbol, accessibilityDescription: nil), hasFavicon: false,
                       title: hit.title, detail: hit.detail, before: cell.shortcut)
        NSLayoutConstraint.activate([cell.shortcut.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -12),
                                     cell.shortcut.centerYAnchor.constraint(equalTo: cell.centerYAnchor)])
        cell.setSelected(hit.id == search.selection); cell.alphaValue = hit.enabled ? 1 : 0.45
        return cell
    }
}
