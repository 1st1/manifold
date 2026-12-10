import AppKit
import SwiftUI

/// Ordered sidebar content with stable tab identity. The application supplies
/// each row, including icons, context menus and any app-specific drag adornment.
public struct WorkspaceSidebar<Tab: Identifiable, Row: View>: View {
    private let tabs: [Tab], spacing: CGFloat, row: (Tab) -> Row
    public init(_ tabs: [Tab], spacing: CGFloat = 4, @ViewBuilder row: @escaping (Tab) -> Row) {
        self.tabs = tabs; self.spacing = spacing; self.row = row
    }
    public var body: some View { VStack(alignment: .leading, spacing: spacing) { ForEach(tabs, content: row) } }
}

enum Zone { case pane(UUID), row(UUID), sidebar(UUID), canvas(UUID) }
private struct DropIndicatorKey: EnvironmentKey {
    static let defaultValue: (@MainActor (WorkspaceDrop) -> AnyView)? = nil
}
private extension EnvironmentValues {
    var dropIndicator: (@MainActor (WorkspaceDrop) -> AnyView)? {
        get { self[DropIndicatorKey.self] }
        set { self[DropIndicatorKey.self] = newValue }
    }
}
public extension View {
    /// Draw a destination row join or pane-edge indicator in its resolved drop bounds.
    /// Reorder gaps are represented by row movement and have no overlay.
    func workspaceDropIndicator<Indicator: View>(
        @ViewBuilder _ indicator: @escaping @MainActor (WorkspaceDrop) -> Indicator
    ) -> some View {
        environment(\.dropIndicator, { AnyView(indicator($0)) })
    }
}
@MainActor final class ZoneView: NSView {
    var indicator: (@MainActor (WorkspaceDrop) -> AnyView)?
    static let mounted = NSHashTable<ZoneView>.weakObjects()
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { Self.mounted.add(self) } else { Self.mounted.remove(self) }
    }
    weak var desktop: WorkspaceDesktop?
    var zone: Zone?
    var spacing: CGFloat = 7
    var axis: Axis = .vertical
    var rowPreview: ((WorkspaceTab) -> AnyView)?
    var headerHeight: CGFloat = 0
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
private struct Marker: NSViewRepresentable {
    @Environment(\.dropIndicator) private var indicator
    let desktop: WorkspaceDesktop, zone: Zone
    var headerHeight: CGFloat = 0
    var spacing: CGFloat = 7
    var axis: Axis = .vertical
    var rowPreview: ((WorkspaceTab) -> AnyView)?
    func makeNSView(context: Context) -> ZoneView { ZoneView() }
    func updateNSView(_ view: ZoneView, context: Context) {
        view.desktop = desktop; view.zone = zone; view.headerHeight = headerHeight
        view.spacing = spacing; view.axis = axis; view.rowPreview = rowPreview; view.indicator = indicator
    }
}

private struct Handle: NSViewRepresentable {
    let desktop: WorkspaceDesktop, item: WorkspaceDrag, click: () -> Void
    func makeNSView(context: Context) -> Grip { Grip() }
    func updateNSView(_ view: Grip, context: Context) { view.desktop = desktop; view.item = item; view.click = click }
}
private struct MountedPane: NSViewRepresentable {
    let pane: LivePane
    let radius: CGFloat
    func makeNSView(context: Context) -> LivePaneHost {
        let host = LivePaneHost()
        host.wantsLayer = true
        host.layer?.masksToBounds = true
        host.layer?.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        host.layer?.cornerCurve = .continuous
        host.layer?.cornerRadius = radius
        host.mount(pane)
        return host
    }
    func updateNSView(_ host: LivePaneHost, context: Context) { host.layer?.cornerRadius = radius; host.mount(pane) }
    static func dismantleNSView(_ host: LivePaneHost, coordinator: ()) { host.unmount() }
}

private final class Divider: NSView {
    var placement: DividerPlacement?
    var resize: ((Double) -> Void)?
    private var anchor: (CGFloat, DividerPlacement)?
    override func resetCursorRects() {
        super.resetCursorRects()
        if !visibleRect.isEmpty { addCursorRect(visibleRect, cursor: placement?.axis == .horizontal ? .resizeLeftRight : .resizeUpDown) }
    }
    override func mouseDown(with event: NSEvent) {
        guard let p = placement else { return }
        anchor = (p.axis == .horizontal ? event.locationInWindow.x : -event.locationInWindow.y, p)
    }
    override func mouseDragged(with event: NSEvent) {
        guard let (origin,p) = anchor else { return }
        let distance = (p.axis == .horizontal ? event.locationInWindow.x : -event.locationInWindow.y) - origin
        if distance != 0 { resize?(p.fraction(forLength: p.firstLength + distance)) }
    }
    override func mouseUp(with event: NSEvent) { anchor = nil }
}
private final class SidebarEdge: NSView {
    var direction: CGFloat = 1 { didSet { if direction != oldValue { anchor = nil } } }
    var width: CGFloat = 0
    var resize: ((CGFloat) -> Void)?
    private var anchor: (x: CGFloat, width: CGFloat)?
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() {
        super.resetCursorRects()
        let rect = bounds.intersection(visibleRect)
        if !rect.isEmpty { addCursorRect(rect, cursor: .resizeLeftRight) }
    }
    override func mouseDown(with event: NSEvent) { anchor = (event.locationInWindow.x, width) }
    override func mouseDragged(with event: NSEvent) {
        if let anchor { resize?(anchor.width + direction * (event.locationInWindow.x - anchor.x)) }
    }
    override func mouseUp(with event: NSEvent) { mouseDragged(with: event); anchor = nil }
    override func cancelOperation(_ sender: Any?) { anchor = nil }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { anchor = nil } }
}
private struct SidebarGrip: NSViewRepresentable {
    let width: CGFloat, direction: CGFloat, resize: (CGFloat) -> Void
    func makeNSView(context: Context) -> SidebarEdge { SidebarEdge() }
    func updateNSView(_ view: SidebarEdge, context: Context) { view.width = width; view.direction = direction; view.resize = resize }
}
private struct ResizeGrip: NSViewRepresentable {
    let placement: DividerPlacement, resize: (Double) -> Void
    func makeNSView(context: Context) -> Divider { Divider() }
    func updateNSView(_ view: Divider, context: Context) { view.placement = placement; view.resize = resize }
}

/// Apply to the part of an interactive tab row that selects on click and drags on movement.
public struct TabDragHandle: ViewModifier {
    fileprivate let desktop: WorkspaceDesktop, tab: WorkspaceTab, selected: Bool
    public func body(content: Content) -> some View {
        content.overlay(Handle(desktop: desktop, item: .tab(tab.id)) { desktop.select(tab: tab.id) })
            .accessibilityLabel(tab.title)
            .accessibilityAction { desktop.select(tab: tab.id) }
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// A row builder supplies appearance only; capture, selection, stationary hit zones,
/// lifted labels, and animated insertion gaps stay together.
public struct WorkspaceTabs<Row: View>: View {
    @ObservedObject var desktop: WorkspaceDesktop
    let window: WorkspaceWindow, height: CGFloat, spacing: CGFloat, axis: Axis, tabWidth: CGFloat
    let row: (WorkspaceTab, Bool, TabDragHandle) -> Row
    let wholeRow: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    public init(desktop: WorkspaceDesktop, window: WorkspaceWindow, height: CGFloat = 34, spacing: CGFloat = 7, axis: Axis = .vertical, tabWidth: CGFloat = 144,
                @ViewBuilder row: @escaping (WorkspaceTab, Bool) -> Row) {
        self.desktop = desktop; self.window = window; self.height = height; self.spacing = spacing; self.axis = axis; self.tabWidth = tabWidth
        self.row = { tab, selected, _ in row(tab, selected) }; wholeRow = true
    }
    public init(desktop: WorkspaceDesktop, window: WorkspaceWindow, height: CGFloat = 34, spacing: CGFloat = 7, axis: Axis = .vertical, tabWidth: CGFloat = 144,
                @ViewBuilder interactiveRow: @escaping (WorkspaceTab, Bool, TabDragHandle) -> Row) {
        self.desktop = desktop; self.window = window; self.height = height; self.spacing = spacing; self.axis = axis; self.tabWidth = tabWidth
        row = interactiveRow; wholeRow = false
    }
    @ViewBuilder private func label(_ tab: WorkspaceTab, selected: Bool) -> some View {
        let handle = TabDragHandle(desktop: desktop, tab: tab, selected: selected)
        let label = row(tab, selected, handle).frame(maxWidth: .infinity).frame(width: axis == .horizontal ? tabWidth : nil, height: height)
        if wholeRow { label.modifier(handle) } else { label }
    }
    public var body: some View {
        let stack = axis == .vertical ? AnyLayout(VStackLayout(alignment: .leading, spacing: spacing)) : AnyLayout(HStackLayout(spacing: spacing))
        ScrollView(axis == .vertical ? .vertical : .horizontal) {
            stack {
                ForEach(window.workspaces) { group in
                    ForEach(group.tabs) { tab in
                        let lifted = desktop.dragFeedback?.source == .tab(tab.id)
                        let offset = desktop.rowOffset(for: tab.id, in: group.tabs, stride: (axis == .vertical ? height : tabWidth) + spacing)
                        label(tab, selected: window.selectedTab == tab.id)
                            .opacity(lifted ? 0 : 1)
                            .offset(x: axis == .horizontal ? offset : 0, y: axis == .vertical ? offset : 0)
                            .animation(reduceMotion || lifted || desktop.dragFeedback?.insertion == nil ? nil : .easeOut(duration: 0.15), value: offset)
                            .background(Marker(desktop: desktop, zone: .row(tab.id), rowPreview: { AnyView(label($0, selected: true)) }))
                    }
                }
            }
            .frame(maxHeight: axis == .horizontal ? .infinity : nil)
        }.scrollIndicators(axis == .horizontal ? .hidden : .automatic)
        .background(Marker(desktop: desktop, zone: .sidebar(window.id), spacing: spacing, axis: axis))
        .onChange(of: axis) { desktop.cancelDrag() }
    }
}

public extension View {
    func workspaceSidebarWidth(_ window: WorkspaceWindow, desktop: WorkspaceDesktop, edge: HorizontalEdge = .leading) -> some View {
        frame(width: window.sidebarWidth).frame(maxHeight: .infinity)
            .overlay(alignment: edge == .leading ? .trailing : .leading) {
                SidebarGrip(width: window.sidebarWidth, direction: edge == .leading ? 1 : -1) { desktop.resizeSidebar(in: window.id, to: $0) }
                    .frame(width: 8).offset(x: edge == .leading ? 4 : -4)
            }.zIndex(1).onChange(of: edge) { desktop.cancelDrag() }
    }
    /// Apply only to the noninteractive region of the header. Sibling fields and buttons keep their own events.
    func paneDragHandle(_ page: PaneDescriptor, desktop: WorkspaceDesktop) -> some View {
        overlay(Handle(desktop: desktop, item: .pane(page.id)) { desktop.focus(pane: page.id); desktop.content(for: page).focus() })
    }
}

public struct PaneActions: View {
    let desktop: WorkspaceDesktop, tab: WorkspaceTab, page: PaneDescriptor
    public init(_ page: PaneDescriptor, tab: WorkspaceTab, desktop: WorkspaceDesktop) {
        self.page = page; self.tab = tab; self.desktop = desktop
    }
    public var body: some View {
        if tab.pages.count > 1 {
            let maximized = tab.maximizedPane == page.id, title = maximized ? "Restore split layout" : "Maximize pane"
            Button { desktop.toggleMaximize(pane: page.id) } label: {
                Image(systemName: maximized ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right").frame(width: 24,height: 24)
            }.accessibilityLabel(title).help("\(title) · ⌘⇧↩")
            .keyboardShortcut(tab.focusedPane == page.id ? KeyboardShortcut(.return, modifiers: [.command,.shift]) : nil)
        }
        Button { desktop.close(.pane(page.id)) } label: { Image(systemName: "xmark").frame(width: 24,height: 24) }
            .accessibilityLabel("Close \(page.title)").help("Close pane")
    }
}

public struct WorkspaceCanvas<Header: View>: View {
    @ObservedObject var desktop: WorkspaceDesktop
    let window: WorkspaceWindow, headerHeight: CGFloat, radius: CGFloat
    let header: (WorkspaceTab, PaneDescriptor) -> Header
    public init(desktop: WorkspaceDesktop, window: WorkspaceWindow, headerHeight: CGFloat = 38, radius: CGFloat = 0,
                @ViewBuilder header: @escaping (WorkspaceTab, PaneDescriptor) -> Header) {
        self.desktop = desktop; self.window = window; self.headerHeight = headerHeight; self.radius = radius; self.header = header
    }
    public var body: some View {
        if let tab = window.current {
            GeometryReader { viewport in
                let geometry = PaneGeometry(layout: tab.maximizedPane.map(PaneLayout.pane) ?? tab.layout, viewport: viewport.size)
                ScrollView([.horizontal,.vertical]) {
                    ZStack(alignment: .topLeading) {
                        ForEach(geometry.panes) { placement in
                            if let page = tab.pages.first(where: { $0.id == placement.id }) {
                                VStack(spacing: 0) {
                                    header(tab,page).frame(height: headerHeight)
                                    MountedPane(pane: desktop.content(for: page), radius: radius)
                                        .simultaneousGesture(TapGesture().onEnded { desktop.focus(pane: page.id) })
                                }.frame(width: placement.frame.width, height: placement.frame.height)
                                .clipShape(RoundedRectangle(cornerRadius: radius))
                                .overlay(Marker(desktop: desktop, zone: .pane(page.id), headerHeight: headerHeight))
                                .offset(x: placement.frame.minX,y: placement.frame.minY)
                            }
                        }
                        ForEach(geometry.dividers) { d in
                            ResizeGrip(placement: d) { desktop.resize(tab: tab.id, divider: d.id, fraction: $0, geometry: geometry) }
                                .frame(width: d.frame.width,height: d.frame.height).offset(x: d.frame.minX,y: d.frame.minY)
                        }
                    }.frame(width: geometry.size.width,height: geometry.size.height,alignment: .topLeading)
                }
            }.background(Marker(desktop: desktop, zone: .canvas(window.id)))
        }
    }
}

/// Minimal unstyled composition for applications that only supply content.
public struct WorkspaceShell: View {
    @ObservedObject var desktop: WorkspaceDesktop
    let windowID: UUID
    public init(desktop: WorkspaceDesktop, windowID: UUID) { self.desktop = desktop; self.windowID = windowID }
    public var body: some View {
        if let window = desktop.windows.first(where: { $0.id == windowID }) {
            HStack(spacing: 0) {
                WorkspaceTabs(desktop: desktop, window: window) { tab, selected in
                    Text(tab.title).fontWeight(selected ? .bold : .regular)
                }.workspaceSidebarWidth(window, desktop: desktop)
                WorkspaceCanvas(desktop: desktop, window: window) { tab,page in
                    HStack {
                        Text(page.title).frame(maxWidth: .infinity,alignment: .leading).paneDragHandle(page,desktop: desktop)
                        PaneActions(page,tab: tab,desktop: desktop)
                    }
                }.padding(PaneGeometry.gap)
            }
        }
    }
}
