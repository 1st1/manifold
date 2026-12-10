import Manifold
import SwiftUI

struct BendWorkspace: View {
    @ObservedObject var desktop: WorkspaceDesktop
    @ObservedObject var settings: Settings
    let windowID: UUID, search: () -> Void, add: () -> Void
    static func configure(_ window: NSWindow) {
        window.isMovable = false; window.isMovableByWindowBackground = false
        window.styleMask.insert(.fullSizeContentView); window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true; window.titlebarSeparatorStyle = .none
        window.isOpaque = false; window.backgroundColor = .clear; window.appearance = NSAppearance(named: .darkAqua)
        window.toolbarStyle = .unified; window.toolbar = NSToolbar(identifier: .init(UUID().uuidString))
    }
    enum Placement: String, CaseIterable {
        case left = "Left", right = "Right", top = "Top", bottom = "Bottom"
        static let key = "studio.tabPlacement"
        var command: String { "Place Tabs: \(rawValue)" }
    }
    @MainActor final class Settings: ObservableObject {
        @Published var placement: Placement {
            didSet { UserDefaults.standard.set(placement.rawValue, forKey: Placement.key) }
        }
        init() {
            placement = UserDefaults.standard.string(forKey: Placement.key).flatMap(Placement.init(rawValue:)) ?? .top
        }
    }
    private var placement: Placement { settings.placement }
    private var horizontal: Bool { placement == .top || placement == .bottom }

    var body: some View {
        if let window = desktop.windows.first(where: { $0.id == windowID }) {
            VStack(spacing: 0) {
                HStack {
                    Image(systemName: "circle.grid.2x3.fill").foregroundStyle(.secondary)
                        .frame(width: 24, height: 34).workspaceWindowDragHandle()
                        .help("Drag to move window").accessibilityLabel("Move window")
                    if placement == .top {
                        strip(window).frame(height: 52).workspaceWindowDragHandle(excludingTabRows: true)
                    } else {
                        Text("Manifold Studio").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                            .frame(height: 52).workspaceWindowDragHandle()
                    }
                    Button(action: search) { Image(systemName: "magnifyingglass") }.accessibilityLabel("Search workspace")
                    Button(action: add) { Image(systemName: "plus") }.accessibilityLabel("New tab")
                }.padding(.leading,80).padding(.trailing,14).frame(height: 52)
                let layout = horizontal ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
                layout {
                    if placement == .left { strip(window) }
                    canvas(window)
                    if placement == .right || placement == .bottom { strip(window) }
                }
            }.onChange(of: placement) { desktop.cancelDrag() }
            .font(.system(size: 12)).buttonStyle(.plain).background(WorkspaceBackdrop(darkening: 0.4)).preferredColorScheme(.dark)
        }
    }
    @ViewBuilder private func strip(_ window: WorkspaceWindow) -> some View {
        let tabs = WorkspaceTabs(desktop: desktop, window: window, axis: horizontal ? .horizontal : .vertical) { tab, selected in
            Label(tab.title, systemImage: tab.pages.count > 1 ? "rectangle.split.2x1" : "rectangle")
                .lineLimit(1).padding(.horizontal,11).frame(maxWidth: .infinity,alignment: .leading).frame(height: 34)
                .modifier(SelectionGlass(selected: selected))
        }.padding(.horizontal,10)
        if horizontal { tabs.frame(height: 42) }
        else { tabs.workspaceSidebarWidth(window, desktop: desktop, edge: placement == .left ? .leading : .trailing) }
    }
    private func canvas(_ window: WorkspaceWindow) -> some View {
        WorkspaceCanvas(desktop: desktop, window: window, headerHeight: 52 - 2 * PaneGeometry.gap, radius: 12) { tab,page in
            HStack {
                Label(page.title, systemImage: page.kind == "web" ? "globe" : "square.and.pencil")
                    .frame(maxWidth: .infinity,alignment: .leading).paneDragHandle(page,desktop: desktop)
                PaneActions(page,tab: tab,desktop: desktop)
            }.padding(.horizontal,8).frame(maxHeight: .infinity).background(WorkspaceBackdrop(darkening: 0.5))
        }.padding(placement == .top ? [.horizontal, .bottom] : .all, PaneGeometry.gap)
    }
}
