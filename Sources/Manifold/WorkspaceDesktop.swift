import AppKit
import Combine

/// A restorable description, not the live view or its process.
public struct PaneDescriptor: Identifiable, Codable, Sendable {
    public var id: UUID
    public var title: String
    public var kind: String
    public var payload: Data?
    public init(_ kind: String, title: String, payload: Data? = nil, id: UUID = UUID()) {
        self.kind = kind; self.title = title; self.payload = payload; self.id = id
    }
}

public struct WorkspaceTab: TiledTab {
    public var id = UUID()
    public var title: String
    public var pages: [PaneDescriptor]
    public var focusedPane: UUID
    public fileprivate(set) var maximizedPane: UUID?
    public var layout: PaneLayout
    public init(title: String, pages: [PaneDescriptor]) {
        let pages = pages.isEmpty ? [PaneDescriptor("empty", title: "Empty")] : pages
        self.title = title; self.pages = pages; focusedPane = pages[0].id
        layout = pages.dropFirst().reduce(.pane(pages[0].id)) { $0.splitting($0.paneIDs.last!, with: $1.id, axis: .horizontal) }
    }
    public static func emptyTab() -> Self { Self(title: "New tab", pages: []) }
    public mutating func removePaneForTransfer(_ id: UUID) {
        guard let next = layout.removing(id) else { return }
        pages.removeAll { $0.id == id }; layout = next
        if maximizedPane == id || pages.count == 1 { maximizedPane = nil }
        if focusedPane == id { focusedPane = next.paneIDs[0] }
    }
}

public struct WorkspaceWindow: TiledWindowModel, Codable, Identifiable, Sendable {
    public var id = UUID()
    public var workspaces: [TabGroup<WorkspaceTab>]
    public var selectedTab: UUID
    private var savedSidebarWidth: CGFloat?
    public fileprivate(set) var sidebarWidth: CGFloat {
        get { min(400, max(200, savedSidebarWidth ?? 250)) }
        set { savedSidebarWidth = min(400, max(200, newValue)) }
    }
    public init(tab: WorkspaceTab) {
        workspaces = [TabGroup(name: "Tabs", tabs: [tab])]; selectedTab = tab.id
    }
    public var current: WorkspaceTab? { workspaces.lazy.flatMap(\.tabs).first { $0.id == selectedTab } }
}

public enum WorkspaceDrag: Equatable {
    case pane(UUID), tab(UUID)
}
public enum WorkspaceDrop: Equatable {
    case beside(UUID, PaneDropEdge)
    case join(UUID)
    case insert(tab: UUID, after: Bool)
    case workspace(UUID)
    case newWindow
}

/// Publishes a completed move once. A transfer never closes or recreates live content.
@MainActor public final class WorkspaceDesktop: ObservableObject {
    @Published public private(set) var windows: [WorkspaceWindow]
    private let factory: (PaneDescriptor) -> LivePane
    private var live: [UUID: LivePane] = [:]
    var detachedFrames: [UUID: CGRect] = [:]
    @Published private(set) var dragFeedback: DragFeedback?
    struct DragFeedback: Equatable {
        let source: WorkspaceDrag
        let target: WorkspaceDrop?
        let insertion: WorkspaceDrop?
    }
    func feedback(source: WorkspaceDrag, target: WorkspaceDrop?) {
        let insertion: WorkspaceDrop?
        if case .insert = target { insertion = target }
        else if case .tab = source, case .join(let tab) = target, dragFeedback?.source == source,
                case .insert(let anchor, _) = dragFeedback?.insertion,
                let a = locate(.tab(anchor), in: windows), let b = locate(.tab(tab), in: windows),
                a.w == b.w, a.g == b.g { insertion = dragFeedback?.insertion }
        else { insertion = nil }
        let next = DragFeedback(source: source, target: target, insertion: insertion)
        if next != dragFeedback { dragFeedback = next }
    }
    weak var trackingGrip: Grip?
    /// Cancel a captured gesture before rearranging its targets.
    public func cancelDrag() { trackingGrip?.cancelOperation(nil) }
    func endDrag() { if dragFeedback != nil { dragFeedback = nil } }
    func origin(of source: WorkspaceDrag) -> (window: WorkspaceWindow, tab: WorkspaceTab)? {
        guard let l = locate(source, in: windows) else { return nil }
        return (windows[l.w], windows[l.w].workspaces[l.g].tabs[l.t])
    }
    func rowOffset(for row: UUID, in tabs: [WorkspaceTab], stride: CGFloat) -> CGFloat {
        guard let feedback = dragFeedback, feedback.source != .tab(row), case .insert(let anchor, let after) = feedback.insertion,
              let t = tabs.firstIndex(where: { $0.id == anchor }), let i = tabs.firstIndex(where: { $0.id == row }) else { return 0 }
        let source: Int
        switch feedback.source {
        case .tab(let id): source = tabs.firstIndex { $0.id == id } ?? -1
        case .pane: source = -1
        }
        return CGFloat(SidebarDragPolicy.slotOffset(index: i, source: source, target: t, after: after)) * stride
    }

    public init(windows: [WorkspaceWindow] = [], factory: @escaping (PaneDescriptor) -> LivePane) {
        self.windows = windows; self.factory = factory
    }
    public func content(for page: PaneDescriptor) -> LivePane {
        if let pane = live[page.id] { return pane }
        let pane = factory(page)
        precondition(pane.id == page.id, "The content factory must preserve its pane ID.")
        live[page.id] = pane
        return pane
    }
    public func snapshot() throws -> Data { try JSONEncoder().encode(windows) }
    public static func decode(_ data: Data) throws -> [WorkspaceWindow] {
        let windows = try JSONDecoder().decode([WorkspaceWindow].self, from: data)
        let tabs = windows.flatMap(\.workspaces).flatMap(\.tabs)
        let pages = tabs.flatMap(\.pages)
        guard windows.allSatisfy(\.isValid), Set(windows.map(\.id)).count == windows.count,
              Set(tabs.map(\.id)).count == tabs.count, Set(pages.map(\.id)).count == pages.count else {
            throw CocoaError(.coderReadCorrupt)
        }
        return windows
    }
    @discardableResult public func openWindow(_ page: PaneDescriptor) -> UUID {
        let window = WorkspaceWindow(tab: .init(title: page.title, pages: [page]))
        windows.append(window); return window.id
    }
    public func openTab(_ page: PaneDescriptor, in window: UUID) {
        guard let i = windows.firstIndex(where: { $0.id == window }) else { return }
        let tab = WorkspaceTab(title: page.title, pages: [page])
        windows[i].workspaces[0].tabs.append(tab); windows[i].selectedTab = tab.id
    }
    private struct Location { let w, g, t: Int }
    private func locate(_ source: WorkspaceDrag, in all: [WorkspaceWindow]) -> Location? {
        for (wi,w) in all.enumerated() { for (gi,g) in w.workspaces.enumerated() {
            for (ti,t) in g.tabs.enumerated() {
                switch source {
                case .tab(t.id): return Location(w: wi, g: gi, t: ti)
                case .pane(let p) where t.pages.contains(where: { $0.id == p }): return Location(w: wi, g: gi, t: ti)
                default: continue
                }
            }
        }}
        return nil
    }
    public func select(tab: UUID) {
        if let l = locate(.tab(tab), in: windows) { _ = windows[l.w].selectExistingTab(tab) }
    }
    public func resizeSidebar(in window: UUID, to width: CGFloat) {
        guard width.isFinite, let i = windows.firstIndex(where: { $0.id == window }),
              windows[i].sidebarWidth != min(400, max(200, width)) else { return }
        windows[i].sidebarWidth = width
    }
    func revealForDrop(tab: UUID, source: UUID) {
        guard let l = locate(.tab(tab), in: windows) else { return }
        var w = windows[l.w]
        if source != tab { w.workspaces[l.g].tabs[l.t].maximizedPane = nil }
        w.selectedTab = tab; windows[l.w] = w
    }
    public func toggleMaximize(pane: UUID) {
        guard let l = locate(.pane(pane), in: windows) else { return }
        var w = windows[l.w], tab = w.workspaces[l.g].tabs[l.t]
        guard tab.pages.count > 1 else { return }
        tab.focusedPane = pane; tab.maximizedPane = tab.maximizedPane == pane ? nil : pane
        w.workspaces[l.g].tabs[l.t] = tab; w.selectedTab = tab.id; windows[l.w] = w
    }
    public func focus(pane: UUID) {
        guard let l = locate(.pane(pane), in: windows) else { return }
        var w = windows[l.w]; let tab = w.workspaces[l.g].tabs[l.t]
        guard w.selectedTab != tab.id || tab.focusedPane != pane else { return }
        if tab.maximizedPane != pane { w.workspaces[l.g].tabs[l.t].maximizedPane = nil }
        w.selectedTab = tab.id; w.workspaces[l.g].tabs[l.t].focusedPane = pane; windows[l.w] = w
    }
    public func split(_ page: PaneDescriptor, beside target: UUID, edge: PaneDropEdge = .right) {
        guard let l = locate(.pane(target), in: windows),
              let next = windows[l.w].workspaces[l.g].tabs[l.t].layout.inserting(page.id, beside: target, edge: edge) else { return }
        var tab = windows[l.w].workspaces[l.g].tabs[l.t]
        tab.layout = next; tab.pages.append(page); tab.focusedPane = page.id; tab.maximizedPane = nil
        windows[l.w].workspaces[l.g].tabs[l.t] = tab
    }
    public func resize(tab id: UUID, divider: UUID, fraction: Double, geometry: PaneGeometry) {
        guard let l = locate(.tab(id), in: windows) else { return }
        let layout = windows[l.w].workspaces[l.g].tabs[l.t].layout
        let next = layout.resizing(divider, to: fraction, geometry: geometry)
        if next != layout { windows[l.w].workspaces[l.g].tabs[l.t].layout = next }
    }
    public func closeWindow(_ id: UUID) {
        guard let window = windows.first(where: { $0.id == id }) else { return }
        windows.removeAll { $0.id == id }
        for page in window.workspaces.flatMap(\.tabs).flatMap(\.pages) { live.removeValue(forKey: page.id)?.close() }
    }
    public func close(_ item: WorkspaceDrag) {
        guard let l = locate(item, in: windows) else { return }
        let tab = windows[l.w].workspaces[l.g].tabs[l.t]
        let ids: [UUID]
        if case .pane(let id) = item, tab.pages.count > 1 {
            windows[l.w].workspaces[l.g].tabs[l.t].removePaneForTransfer(id); ids = [id]
        } else {
            var next = windows
            removeTab(l, from: &next); windows = next; ids = tab.pages.map(\.id)
        }
        for id in ids { live.removeValue(forKey: id)?.close() }
    }
    private func removeTab(_ l: Location, from all: inout [WorkspaceWindow]) {
        let removed = all[l.w].workspaces[l.g].tabs.remove(at: l.t)
        if all[l.w].workspaces[l.g].tabs.isEmpty { all[l.w].workspaces.remove(at: l.g) }
        if all[l.w].workspaces.isEmpty { all.remove(at: l.w) }
        else if all[l.w].selectedTab == removed.id { all[l.w].selectedTab = all[l.w].workspaces[0].tabs[0].id }
    }
    @discardableResult public func drop(_ source: WorkspaceDrag, at target: WorkspaceDrop) -> Bool {
        var next = windows
        guard let l = locate(source, in: next) else { return false }
        let original = next[l.w].workspaces[l.g].tabs[l.t]
        if case .beside(let id, _) = target, let d = locate(.pane(id), in: next),
           next[d.w].workspaces[d.g].tabs[d.t].maximizedPane != nil { return false }
        var payload = original
        if case .pane(let id) = source, original.pages.count > 1 {
            if case .beside(let neighbor, let edge) = target, original.layout.paneIDs.contains(neighbor) {
                guard let layout = original.layout.moving(id, beside: neighbor, edge: edge) else { return false }
                next[l.w].workspaces[l.g].tabs[l.t].layout = layout
                next[l.w].workspaces[l.g].tabs[l.t].focusedPane = id
                windows = next; return true
            }
            if case .join(original.id) = target { return false }
            let page = original.pages.first { $0.id == id }!
            payload = WorkspaceTab(title: page.title, pages: [page])
            next[l.w].workspaces[l.g].tabs[l.t].removePaneForTransfer(id)
        } else { removeTab(l, from: &next) }
        switch target {
        case .newWindow: next.append(.init(tab: payload))
        case .workspace(let group):
            if payload.id == original.id, windows[l.w].workspaces[l.g].id == group { return false }
            guard let w = next.firstIndex(where: { $0.workspaces.contains { $0.id == group } }),
                  next[w].land(payload, at: .workspace(group)) else { return false }
        case .insert(let tab, let after):
            guard let d = locate(.tab(tab), in: next) else { return false }
            guard next[d.w].land(payload, at: .insert(relativeTo: tab, after: after)) else { return false }
        case .beside, .join:
            let d: Location, anchor: UUID?, edge: PaneDropEdge
            switch target {
            case .beside(let pane, let side):
                guard let loc = locate(.pane(pane), in: next) else { return false }
                (d,anchor,edge) = (loc,pane,side)
            case .join(let tab):
                guard let loc = locate(.tab(tab), in: next) else { return false }
                // A pane joins beside the destination's focused pane; a whole
                // dragged tab joins its intact tree beside the destination tree.
                d = loc; edge = .right
                if case .pane = source { anchor = next[loc.w].workspaces[loc.g].tabs[loc.t].focusedPane }
                else { anchor = nil }
            default: return false
            }
            let tabID = next[d.w].workspaces[d.g].tabs[d.t].id
            next[d.w].workspaces[d.g].tabs[d.t].maximizedPane = nil
            guard next[d.w].land(payload, at: .join(tab: tabID, pane: anchor, edge: edge)) else { return false }
        }
        windows = next; return true
    }
}
