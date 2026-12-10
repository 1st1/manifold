import Foundation

/// Applications supply pane descriptors and any policies that accompany a structural move.
public protocol TiledTab: Identifiable, Codable, Sendable where ID == UUID {
    associatedtype Page: Identifiable & Codable & Sendable where Page.ID == UUID
    var title: String { get set }
    var layout: PaneLayout { get set }
    var pages: [Page] { get set }
    var focusedPane: UUID { get set }
    init(title: String, pages: [Page])
    static func emptyTab() -> Self
    mutating func removePaneForTransfer(_ id: UUID)
    mutating func didJoin(_ source: Self)
}
public extension TiledTab {
    mutating func didJoin(_ source: Self) {}
    var hasValidLayout: Bool {
        let paneIDs = layout.paneIDs
        let pageIDs = Set(pages.map(\.id))
        return !pages.isEmpty && pageIDs.count == pages.count && paneIDs.count == pages.count
            && Set(paneIDs) == pageIDs && pageIDs.contains(focusedPane)
    }

}

public protocol TiledWindowModel {
    associatedtype Tab: TiledTab
    var workspaces: [TabGroup<Tab>] { get set }
    var selectedTab: UUID { get set }
}

public struct TabGroup<Tab: TiledTab>: Codable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var tabs: [Tab]
    public init(name: String, tabs: [Tab] = [Tab.emptyTab()]) {
        id = UUID(); self.name = name; self.tabs = tabs
    }
}

public enum SidebarSide: String, Codable, CaseIterable, Sendable {
    case left, right
}

public struct TabCycle: Equatable, Sendable {
    public let order: [UUID]
    public let index: Int
    public var target: UUID { order[index] }
}

public enum TabLanding {
    case insert(relativeTo: UUID, after: Bool)
    case workspace(UUID)
    case join(tab: UUID, pane: UUID?, edge: PaneDropEdge)
}

public extension TiledWindowModel {
    /// Pure destination half of a transfer. Commit only after the incoming
    /// identities and landing site are validated, including for same-window moves.
    mutating func land(_ incoming: Tab, at destination: TabLanding) -> Bool {
        guard incoming.hasValidLayout, acceptsWindowPayload(incoming) else { return false }
        switch destination {
        case .insert(let anchor, let after):
            guard let g = workspaces.firstIndex(where: { $0.tabs.contains { $0.id == anchor } }),
                  let i = workspaces[g].tabs.firstIndex(where: { $0.id == anchor }) else { return false }
            workspaces[g].tabs.insert(incoming, at: i + (after ? 1 : 0)); selectedTab = incoming.id
        case .workspace(let id):
            guard let g = workspaces.firstIndex(where: { $0.id == id }) else { return false }
            workspaces[g].tabs.append(incoming); selectedTab = incoming.id
        case .join(let tab, let pane, let edge):
            guard let g = workspaces.firstIndex(where: { $0.tabs.contains { $0.id == tab } }) else { return false }
            var copy = self
            copy.workspaces[g].tabs.append(incoming)
            guard copy.joinTabs(incoming.id, into: tab, beside: pane, edge: edge) else { return false }
            self = copy
        }
        return true
    }
    // Moving a pane is atomic: its identity and address survive, and no closed
    // item is created. Keep an empty source workspace usable with a blank tab.
    mutating func transferPane(_ source: UUID, from sourceTabID: UUID,
                                     beside target: UUID, in targetTabID: UUID, edge: PaneDropEdge) -> Bool {
        guard sourceTabID != targetTabID,
              let sourceTab = workspaces.flatMap(\.tabs).first(where: { $0.id == sourceTabID }),
              let page = sourceTab.pages.first(where: { $0.id == source }),
              let wi = workspaces.firstIndex(where: { $0.tabs.contains { $0.id == targetTabID } }),
              let ti = workspaces[wi].tabs.firstIndex(where: { $0.id == targetTabID }),
              let layout = workspaces[wi].tabs[ti].layout.inserting(source, beside: target, edge: edge) else { return false }
        workspaces[wi].tabs[ti].layout = layout
        workspaces[wi].tabs[ti].pages.append(page)
        workspaces[wi].tabs[ti].focusedPane = source
        removeTransferredPane(source, from: sourceTabID)
        selectedTab = targetTabID
        return true
    }

    mutating func detachPane(_ source: UUID, from sourceTabID: UUID, into workspaceID: UUID, title: String,
                                    relativeTo anchor: UUID? = nil, after: Bool = false) -> UUID? {
        guard let sourceTab = workspaces.flatMap(\.tabs).first(where: { $0.id == sourceTabID }),
              let page = sourceTab.pages.first(where: { $0.id == source }),
              let wi = workspaces.firstIndex(where: { $0.id == workspaceID }) else { return nil }
        // A single-pane tab dropped into its existing workspace is already detached.
        guard sourceTab.pages.count > 1 || !workspaces[wi].tabs.contains(where: { $0.id == sourceTabID }) else { return nil }
        let tab = Tab(title: title, pages: [page])
        if let anchor {
            guard let index = workspaces[wi].tabs.firstIndex(where: { $0.id == anchor }) else { return nil }
            workspaces[wi].tabs.insert(tab, at: index + (after ? 1 : 0))
        } else {
            workspaces[wi].tabs.append(tab)
        }
        removeTransferredPane(source, from: sourceTabID)
        selectedTab = tab.id
        return tab.id
    }

    // Keep the source split tree intact, either beside a destination pane or
    // alongside the entire destination layout for a direct sidebar drop.
    mutating func joinTabs(_ sourceID: UUID, into destinationID: UUID,
                                  beside target: UUID? = nil, edge: PaneDropEdge = .right) -> Bool {
        guard sourceID != destinationID,
              let source = workspaces.flatMap(\.tabs).first(where: { $0.id == sourceID }),
              let sourceWorkspace = workspaces.firstIndex(where: { $0.tabs.contains { $0.id == sourceID } }),
              let wi = workspaces.firstIndex(where: { $0.tabs.contains { $0.id == destinationID } }),
              let ti = workspaces[wi].tabs.firstIndex(where: { $0.id == destinationID }) else { return false }
        let destination = workspaces[wi].tabs[ti]
        guard source.hasValidLayout, destination.hasValidLayout, Set(source.layout.paneIDs).isDisjoint(with: destination.layout.paneIDs) else { return false }
        let layout: PaneLayout
        if let target {
            guard let inserted = destination.layout.inserting(source.layout, beside: target, edge: edge) else { return false }
            layout = inserted
        } else {
            layout = .split(id: UUID(), axis: edge.axis, fraction: 0.5,
                            first: edge.isBefore ? source.layout : destination.layout,
                            second: edge.isBefore ? destination.layout : source.layout)
        }
        workspaces[wi].tabs[ti].layout = layout
        workspaces[wi].tabs[ti].pages.append(contentsOf: source.pages)
        workspaces[wi].tabs[ti].didJoin(source)
        workspaces[wi].tabs[ti].focusedPane = source.focusedPane
        workspaces[sourceWorkspace].tabs.removeAll { $0.id == sourceID }
        if workspaces[sourceWorkspace].tabs.isEmpty { workspaces[sourceWorkspace].tabs.append(Tab.emptyTab()) }
        selectedTab = destinationID
        return true
    }

    private mutating func removeTransferredPane(_ source: UUID, from tabID: UUID) {
        guard let wi = workspaces.firstIndex(where: { $0.tabs.contains { $0.id == tabID } }),
              let ti = workspaces[wi].tabs.firstIndex(where: { $0.id == tabID }) else { return }
        if workspaces[wi].tabs[ti].pages.count > 1 {
            workspaces[wi].tabs[ti].removePaneForTransfer(source)
        } else {
            workspaces[wi].tabs.remove(at: ti)
            if workspaces[wi].tabs.isEmpty { workspaces[wi].tabs.append(Tab.emptyTab()) }
        }
    }

    mutating func selectExistingTab(_ id: UUID) -> Bool {
        guard workspaces.contains(where: { $0.tabs.contains { $0.id == id } }) else { return false }
        selectedTab = id
        return true
    }

    func cycleStep(_ cycle: TabCycle?, order: [UUID], step: Int) -> TabCycle? {
        let frozen = cycle?.order ?? order
        guard frozen.count > 1 else { return nil }
        let index = ((cycle?.index ?? 0) + step + frozen.count) % frozen.count
        return TabCycle(order: frozen, index: index)
    }

    func highlightCycle(_ cycle: TabCycle?, index: Int) -> TabCycle? {
        guard let cycle, index >= 0, index < cycle.order.count else { return cycle }
        return TabCycle(order: cycle.order, index: index)
    }

    func reconcileCycle(_ cycle: TabCycle?) -> TabCycle? {
        guard let cycle else { return nil }
        let available = Set(workspaces.flatMap(\.tabs).map(\.id))
        let order = cycle.order.filter { available.contains($0) }
        if order.count == cycle.order.count { return cycle }
        guard order.count > 1 else { return nil }
        let target = cycle.order[cycle.index]
        let index = order.firstIndex(where: { $0 == target }) ?? min(cycle.index, order.count - 1)
        return TabCycle(order: order, index: index)
    }

    func finishCycle(_ cycle: TabCycle?, commit: Bool) -> UUID? {
        guard commit, let cycle else { return nil }
        let target = cycle.order[cycle.index]
        guard workspaces.contains(where: { $0.tabs.contains { $0.id == target } }) else { return nil }
        return target
    }

    func selectionHistory(_ previous: [UUID]) -> [UUID] {
        let available = Set(workspaces.flatMap(\.tabs).map(\.id))
        var ordered = previous.filter { available.contains($0) && $0 != selectedTab }
        ordered.insert(selectedTab, at: 0)
        return ordered
    }

    func transfersLastTab(_ original: Tab, paneID: UUID? = nil) -> Bool {
        return workspaces.flatMap(\.tabs).count == 1 && (paneID == nil || original.pages.count == 1)
    }

    func acceptsWindowPayload(_ incoming: Tab) -> Bool {
        let movedIDs = Set(incoming.pages.map(\.id))
        return !workspaces.flatMap(\.tabs).contains { tab in
            tab.id == incoming.id || tab.pages.contains { movedIDs.contains($0.id) }
        }
    }

    mutating func releaseWindowPayload(_ tabID: UUID, paneID: UUID? = nil) -> Bool {
        guard let wi = workspaces.firstIndex(where: { $0.tabs.contains { $0.id == tabID } }),
              let ti = workspaces[wi].tabs.firstIndex(where: { $0.id == tabID }) else { return false }
        let original = workspaces[wi].tabs[ti]
        if let paneID {
            guard original.pages.contains(where: { $0.id == paneID }) else { return false }
            if original.pages.count > 1 {
                workspaces[wi].tabs[ti].removePaneForTransfer(paneID)
                return true
            }
        }
        workspaces[wi].tabs.remove(at: ti)
        if workspaces[wi].tabs.isEmpty { workspaces[wi].tabs.append(Tab.emptyTab()) }
        if selectedTab == tabID { selectedTab = workspaces[wi].tabs[min(ti, workspaces[wi].tabs.count - 1)].id }
        return true
    }

    var isValid: Bool {
        let tabs = workspaces.flatMap(\.tabs)
        let pages = tabs.flatMap(\.pages)
        return !workspaces.isEmpty && workspaces.allSatisfy { !$0.tabs.isEmpty }
            && Set(workspaces.map(\.id)).count == workspaces.count
            && Set(tabs.map(\.id)).count == tabs.count
            && Set(pages.map(\.id)).count == pages.count
            && tabs.contains { $0.id == selectedTab }
            && tabs.allSatisfy(\.hasValidLayout)
    }
}
