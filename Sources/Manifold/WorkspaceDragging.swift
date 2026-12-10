import AppKit
import SwiftUI

/// For custom titlebars configured with NSWindow.isMovable = false. Only a
/// press originating in this view can move the window; there is no competing
/// WindowServer titlebar drag to cancel after a tab has already been pressed.
final class WindowMoveGrip: NSView {
    var excludingTabRows = false
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        if excludingTabRows, let window {
            // Only claim the initial press. Scroll-wheel and hover events
            // still belong to the strip, including in its unused space.
            let pressing = (window as? WorkspaceTrackingWindow)?.dispatchingPress ?? (NSApp.currentEvent?.type == .leftMouseDown)
            guard pressing else { return nil }
            let p = convert(convert(point, from: superview), to: nil)
            if ZoneView.mounted.allObjects.contains(where: { row in
                guard case .row = row.zone, row.window === window, !row.isHiddenOrHasHiddenAncestor else { return false }
                return row.bounds.intersection(row.visibleRect).contains(row.convert(p, from: nil))
            }) { return nil }
        }
        return hit
    }
    private var anchor: (mouse: CGPoint, origin: CGPoint)?
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        guard let window, !window.styleMask.contains(.fullScreen) else { return }
        if event.clickCount == 2 { window.performZoom(nil); return }
        anchor = (window.convertPoint(toScreen: event.locationInWindow), window.frame.origin)
    }
    override func mouseDragged(with event: NSEvent) {
        guard let window, let anchor else { return }
        let point = window.convertPoint(toScreen: event.locationInWindow)
        window.setFrameOrigin(.init(x: anchor.origin.x + point.x - anchor.mouse.x,
                                    y: anchor.origin.y + point.y - anchor.mouse.y))
    }
    override func mouseUp(with event: NSEvent) { anchor = nil }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); anchor = nil }
}

private struct MoveWindowHandle: NSViewRepresentable {
    var excludingTabRows = false
    func makeNSView(context: Context) -> WindowMoveGrip { WindowMoveGrip() }
    func updateNSView(_ view: WindowMoveGrip, context: Context) { view.excludingTabRows = excludingTabRows }
}
public extension View {
    /// Mark a noninteractive region as a window handle, separate from tab handles.
    func workspaceWindowDragHandle(excludingTabRows: Bool = false) -> some View {
        overlay(MoveWindowHandle(excludingTabRows: excludingTabRows))
    }
}

/// AppKit must register a real mouse-down view to route the physical drag,
/// including movement outside the titlebar. A SwiftUI row can be replaced
/// while its tab is lifted; this window-owned view stays mounted until release.
@MainActor private final class TitlebarMouseTarget: NSView {
    weak var pending: Grip?
    private weak var pressed: Grip?
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { pending == nil ? nil : super.hitTest(point) }
    override func mouseDown(with event: NSEvent) {
        guard let grip = pending, let window = window as? WorkspaceTrackingWindow else { return }
        grip.mouseDown(with: event)
        pressed = grip; window.capturedGrip = grip
    }
    override func mouseDragged(with event: NSEvent) { pressed?.mouseDragged(with: event) }
    override func mouseUp(with event: NSEvent) { let grip = pressed; pressed = nil; grip?.mouseUp(with: event) }
}

@MainActor final class WorkspaceTrackingWindow: NSWindow {
    fileprivate var dispatchingPress = false
    var capturedGrip: Grip?
    private let mouseTarget = TitlebarMouseTarget()
    private var titlebarPress = false
    private var wasMovable = false
    private var explicitTabPress = false
    private weak var moveGrip: WindowMoveGrip?
    override func sendEvent(_ event: NSEvent) {
        let previous = dispatchingPress
        dispatchingPress = event.type == .leftMouseDown
        defer { dispatchingPress = previous }
        if let moveGrip {
            switch event.type {
            case .leftMouseDragged: moveGrip.mouseDragged(with: event); return
            case .leftMouseUp: self.moveGrip = nil; moveGrip.mouseUp(with: event); return
            case .leftMouseDown: self.moveGrip = nil
            default: break
            }
        }
        if explicitTabPress {
            switch event.type {
            case .leftMouseDragged: capturedGrip?.mouseDragged(with: event); return
            case .leftMouseUp: explicitTabPress = false; capturedGrip?.mouseUp(with: event); return
            case .leftMouseDown: explicitTabPress = false; capturedGrip?.cancelOperation(nil)
            case .keyDown where event.keyCode == 53: capturedGrip?.cancelOperation(nil); return
            default: break
            }
        }
        if let capturedGrip {
            switch event.type {
            case .leftMouseDragged:
                if titlebarPress { super.sendEvent(event) } else { capturedGrip.mouseDragged(with: event) }
                return
            case .leftMouseUp:
                if titlebarPress { super.sendEvent(event); return }
                capturedGrip.mouseUp(with: event)
            case .leftMouseDown: capturedGrip.cancelOperation(nil)
            case .keyDown where event.keyCode == 53: capturedGrip.cancelOperation(nil); return
            default: break
            }
        }
        // A full-size content view shares this band with AppKit's movable
        // titlebar. Claim an actual tab handle *before* native drag tracking
        // starts, not after the first mouseDragged. Blank chrome and sibling
        // controls continue through AppKit's normal dispatch.
        if event.type == .leftMouseDown, styleMask.contains(.fullSizeContentView),
           event.locationInWindow.y >= contentLayoutRect.maxY, let contentView,
           attachedSheet == nil, let frameView = contentView.superview {
            let hit = contentView.hitTest(frameView.convert(event.locationInWindow, from: nil))
            if !isMovable, let handle = hit as? WindowMoveGrip {
                if !isKeyWindow { makeKeyAndOrderFront(nil) }
                moveGrip = handle; handle.mouseDown(with: event); return
            }
            guard let grip = hit as? Grip, case .tab = grip.item else { super.sendEvent(event); return }
            if !isMovable {
                if !isKeyWindow { makeKeyAndOrderFront(nil) }
                grip.mouseDown(with: event)
                capturedGrip = grip; explicitTabPress = true
                return
            }
            if mouseTarget.superview !== frameView {
                mouseTarget.frame = frameView.bounds
                mouseTarget.autoresizingMask = [.width, .height]
                frameView.addSubview(mouseTarget, positioned: .above, relativeTo: nil)
            }
            mouseTarget.pending = grip
            wasMovable = isMovable; isMovable = false
            titlebarPress = true
            super.sendEvent(event)
            mouseTarget.pending = nil
            if capturedGrip == nil && titlebarPress { isMovable = wasMovable; titlebarPress = false }
            return
        }
        super.sendEvent(event)
    }
    func release(_ grip: Grip) {
        guard capturedGrip === grip else { return }
        capturedGrip = nil
        if titlebarPress { isMovable = wasMovable; titlebarPress = false }
    }
}

/// Capture belongs to the source window, not to the selected tab's SwiftUI tree.
/// The pressed view can disappear when a spring-loaded destination tab opens.
@MainActor final class Grip: NSView {
    weak var desktop: WorkspaceDesktop?
    var item: WorkspaceDrag?
    var click: (() -> Void)?
    private weak var owner: NSWindow?
    private var source: WorkspaceDrag?
    private var start: NSPoint?
    private(set) var preview: NSPanel?
    private var renderedTarget: WorkspaceDrop?
    private(set) var floatingRow: NSView?
    private var downInRow: CGPoint?
    private var badge: NSPanel?
    private(set) var tearOffCard: NSPanel?
    private var badgeTitle = ""
    private var borrowed: (view: LivePaneHost, pane: LivePane, previous: LivePaneHost?)?
    private var monitor: Any?
    private var hoverTask: Task<Void, Never>?
    private var pendingTab: UUID?
    private var previewedTab: UUID?
    private var heldSlot: SidebarDragHit?
    private weak var slotWindow: NSWindow?
    private var lastPoint: NSPoint?

    override var mouseDownCanMoveWindow: Bool { false }
    override func resetCursorRects() {
        super.resetCursorRects()
        if !visibleRect.isEmpty { addCursorRect(visibleRect, cursor: .openHand) }
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        cancelOperation(nil)
        desktop?.cancelDrag(); desktop?.trackingGrip = self
        owner = window; source = item; start = event.locationInWindow
        if let owner {
            for name in [NSWindow.willCloseNotification, NSWindow.didResignKeyNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(cancelCapture), name: name, object: owner)
            }
            NotificationCenter.default.addObserver(self, selector: #selector(cancelCapture),
                name: NSApplication.didResignActiveNotification, object: NSApp)
        }
        if case .pane(let id) = source { desktop?.focus(pane: id) }
    }
    override func mouseDragged(with event: NSEvent) {
        guard let start, let owner, let source, let desktop, let origin = desktop.origin(of: source) else {
            cancelOperation(nil); return
        }
        let point = (event.window ?? owner).convertPoint(toScreen: event.locationInWindow)
        let down = owner.convertPoint(toScreen: start)
        guard preview != nil || hypot(point.x-down.x, point.y-down.y) >= 5 else { return }
        if preview == nil {
            let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.ignoresMouseEvents = true; p.isOpaque = false; p.backgroundColor = .clear
            p.level = .floating; p.hasShadow = false
            preview = p
            if case .tab(let id) = source, let row = ZoneView.mounted.allObjects.first(where: {
                if case .row(id) = $0.zone { $0.window === owner && $0.desktop === desktop } else { false }
            }) {
                let rect = owner.convertToScreen(row.convert(row.bounds, to: nil))
                downInRow = .init(x: down.x - rect.minX, y: down.y - rect.minY)
            }
            // Retain the capture until release, Escape, a new press, deactivation,
            // or window teardown. Movement stays in screen coordinates after reparenting.
            if let native = owner as? WorkspaceTrackingWindow {
                native.capturedGrip = self
            } else {
              monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [self] event in
                switch event.type {
                case .keyDown where event.keyCode == 53: cancelOperation(nil); return nil
                case .leftMouseDown: cancelOperation(nil)
                case .leftMouseDragged: mouseDragged(with: event); return nil
                case .leftMouseUp: mouseUp(with: event)
                default: break
                }
                return event
              }
            }
            if case .tab = source, origin.window.selectedTab != origin.tab.id { desktop.select(tab: origin.tab.id) }
        }
        if case .tab = source, window === owner, let scroll = enclosingScrollView, let doc = scroll.documentView {
            // NSView.autoscroll follows the pointer on both axes, even below
            // a one-row strip. Scroll only the overflowing axis of the list.
            let clip = scroll.contentView, visible = clip.bounds
            if let row = ZoneView.mounted.allObjects.first(where: { z in
                if case .sidebar = z.zone { return z.window === owner && z.desktop === desktop }; return false
            }) {
                let horizontal = row.axis == .horizontal
                let p = clip.convert(event.locationInWindow, from: nil)
                let extent = horizontal ? visible.width : visible.height
                let length = horizontal ? doc.frame.width : doc.frame.height
                let cross = horizontal ? p.y-visible.minY : p.x-visible.minX
                let along = horizontal ? p.x-visible.minX : p.y-visible.minY
                if length > extent, cross >= 0, cross <= (horizontal ? visible.height : visible.width),
                   along >= 0, along <= extent {
                    let delta = along < 16 ? along-16 : max(0, along-extent+16)
                    if delta != 0 {
                        let next = visible.offsetBy(dx: horizontal ? delta : 0, dy: horizontal ? 0 : delta)
                        clip.scroll(to: clip.constrainBoundsRect(next).origin); scroll.reflectScrolledClipView(clip)
                    }
                }
            }
        }
        update(at: point)
    }
    private struct Hit {
        var target: WorkspaceDrop?
        var rect: NSRect?
        var window: NSWindow?
        var hover: UUID?
        var previewCanvas: ZoneView?
        var inSidebar = false
        var marker: ZoneView?
    }
    private func update(at point: CGPoint) {
        guard let source, let desktop else { return }
        lastPoint = point
        let hit = destination(point, previewing: true)
        desktop.feedback(source: source, target: hit.target)
        showCanvas(hit.previewCanvas)
        if let window = hit.window, window !== owner,
           NSApp.orderedWindows.first(where: { !isOverlay($0) }) !== window { window.orderFront(nil) }
        if let rect = hit.rect, let target = hit.target {
            if renderedTarget != target {
                if let indicator = hit.marker?.indicator {
                    let view = NSHostingView(rootView: indicator(target))
                    view.sizingOptions = []; view.safeAreaRegions = []
                    preview?.appearance = hit.window?.effectiveAppearance
                    preview?.contentView = view
                } else {
                    let view = NSView()
                    view.wantsLayer = true
                    view.layer?.borderWidth = 1
                    view.layer?.borderColor = NSColor.systemBlue.withAlphaComponent(0.9).cgColor
                    view.layer?.backgroundColor = NSColor.systemBlue.withAlphaComponent(0.22).cgColor
                    if case .join = target { view.layer?.cornerRadius = max(0, rect.height / 2 - 0.5) }
                    else { view.layer?.cornerRadius = 9 }
                    preview?.contentView = view
                }
                renderedTarget = target
            }
            if preview?.frame != rect { preview?.setFrame(rect, display: true) }
            if preview?.isVisible == false { preview?.orderFront(nil) }
        } else {
            if preview?.isVisible == true { preview?.orderOut(nil) }
            renderedTarget = nil
        }
        let rowWindow: NSWindow?
        switch source {
        case .tab: rowWindow = hit.window === owner ? owner : nil
        case .pane: rowWindow = hit.inSidebar ? hit.window : nil
        }
        if let rowWindow { showRow(in: rowWindow, at: point, source: source) }
        else { floatingRow?.isHidden = true }
        if case .tab = source, hit.target == .newWindow || (hit.window !== owner && hit.target != nil),
           let tab = desktop.origin(of: source)?.tab {
            showTearOffCard(tab, at: point)
        } else { tearOffCard?.orderOut(nil) }
        let joining: Bool = switch hit.target { case .join, .beside: true; default: false }
        if case .tab = source, joining, hit.window === owner {
            showBadge("Join tabs", at: point)
        } else if case .pane = source, rowWindow == nil && (hit.target == .newWindow || (hit.window != nil && hit.window !== owner)) {
            let origin = desktop.origin(of: source)
            let title: String
            if case .pane(let id) = source {
                title = origin?.tab.pages.first(where: { $0.id == id })?.title ?? "Pane"
            } else { title = origin?.tab.title ?? "Tab" }
            showBadge(title, at: point)
        } else { badge?.orderOut(nil) }
        springLoad(hit.hover)
    }
    private func showRow(in window: NSWindow, at point: CGPoint, source: WorkspaceDrag) {
        guard let desktop, let origin = desktop.origin(of: source), let root = window.contentView else { return }
        let marker = ZoneView.mounted.allObjects.first { z in
            if case .row = z.zone { z.window === window && z.desktop === desktop && !z.isHiddenOrHasHiddenAncestor } else { false }
        }
        let row: NSView
        if let existing = floatingRow { row = existing }
        else {
            let tab: WorkspaceTab
            if case .pane(let id) = source, let page = origin.tab.pages.first(where: { $0.id == id }) {
                tab = WorkspaceTab(title: page.title, pages: [page])
            } else { tab = origin.tab }
            let label = marker?.rowPreview?(tab) ?? AnyView(Text(tab.title))
            let view = NSHostingView(rootView: label.allowsHitTesting(false).accessibilityHidden(true))
            view.sizingOptions = []; view.safeAreaRegions = []
            floatingRow = view; row = view
        }
        if row.superview !== root { root.addSubview(row, positioned: .above, relativeTo: nil) }
        let size = marker?.bounds.size ?? CGSize(width: origin.window.sidebarWidth, height: 34)
        let grab = downInRow ?? CGPoint(x: size.width/2, y: size.height/2)
        let screenRect = CGRect(origin: CGPoint(x: point.x-grab.x, y: point.y-grab.y), size: size)
        row.frame = root.convert(window.convertFromScreen(screenRect), from: nil)
        row.isHidden = false
    }
    private func isOverlay(_ w: NSWindow) -> Bool { w === preview || w === badge || w === tearOffCard }
    private func showTearOffCard(_ tab: WorkspaceTab, at point: CGPoint) {
        let panel: NSPanel
        if let tearOffCard { panel = tearOffCard } else {
            let size = owner?.frame.size ?? CGSize(width: 940, height: 580)
            let width = desktop?.origin(of: .tab(tab.id))?.window.sidebarWidth ?? 250
            let geometry = PaneGeometry(layout: tab.layout, viewport: CGSize(width: max(1, size.width-width), height: size.height))
            let scale = min(232 / geometry.size.width, 150 / geometry.size.height)
            let card = VStack(alignment: .leading, spacing: 4) {
                Label(tab.title, systemImage: "macwindow").font(.caption.bold()).lineLimit(1)
                ZStack(alignment: .topLeading) {
                    ForEach(geometry.panes) { placement in
                        if let page = tab.pages.first(where: { $0.id == placement.id }) {
                            Text(page.title)
                                .font(.caption2).lineLimit(1).padding(3)
                                .frame(width: placement.frame.width * scale, height: placement.frame.height * scale)
                                .background(.primary.opacity(0.12), in: RoundedRectangle(cornerRadius: 3))
                                .offset(x: placement.frame.minX * scale, y: placement.frame.minY * scale)
                        }
                    }
                }.frame(width: geometry.size.width * scale, height: geometry.size.height * scale, alignment: .topLeading)
            }.padding(6).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            let host = NSHostingView(rootView: card)
            panel = NSPanel(contentRect: .zero, styleMask: [.borderless,.nonactivatingPanel], backing: .buffered, defer: false)
            panel.backgroundColor = .clear; panel.isOpaque = false; panel.hasShadow = true
            panel.ignoresMouseEvents = true; panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
            panel.contentView = host; panel.setContentSize(host.fittingSize)
            tearOffCard = panel
        }
        panel.setFrameOrigin(CGPoint(x: point.x+12, y: point.y-panel.frame.height-12))
        if !panel.isVisible { panel.orderFront(nil) }
    }
    private func showBadge(_ title: String, at point: NSPoint) {
        let panel: NSPanel
        if let badge { panel = badge } else {
            panel = NSPanel(contentRect: .zero, styleMask: [.borderless,.nonactivatingPanel], backing: .buffered, defer: false)
            panel.isOpaque = false; panel.backgroundColor = .clear; panel.ignoresMouseEvents = true
            panel.level = .floating; panel.hasShadow = true
            badge = panel
        }
        if badgeTitle != title || panel.contentView == nil {
            badgeTitle = title
            let label = NSTextField(labelWithString: title)
            label.font = .systemFont(ofSize: 12, weight: .medium)
            label.textColor = .white; label.alignment = .center; label.lineBreakMode = .byTruncatingTail
            let size = CGSize(width: min(240, max(100, label.intrinsicContentSize.width + 24)), height: 26)
            let view = NSView(frame: CGRect(origin: .zero, size: size))
            view.wantsLayer = true
            view.layer?.cornerRadius = 12
            view.layer?.backgroundColor = NSColor(calibratedWhite: 0.18, alpha: 0.96).cgColor
            label.frame = CGRect(x: 8, y: (26-label.intrinsicContentSize.height)/2, width: size.width-16, height: label.intrinsicContentSize.height)
            view.addSubview(label)
            panel.contentView = view
            panel.setContentSize(size)
        }
        panel.setFrameOrigin(.init(x: point.x+12, y: point.y-38))
        if !panel.isVisible { panel.orderFront(nil) }
    }
    private func showCanvas(_ marker: ZoneView?) {
        guard let marker, let window = marker.window, let root = window.contentView,
              case .pane(let id) = source, let desktop, let origin = desktop.origin(of: .pane(id)),
              let page = origin.tab.pages.first(where: { $0.id == id }) else { restoreCanvas(); return }
        let pane = desktop.content(for: page)
        if borrowed?.view.window !== window { restoreCanvas() }
        if borrowed == nil {
            let surface = LivePaneHost()
            borrowed = (surface, pane, pane.host)
            root.addSubview(surface, positioned: .above, relativeTo: nil)
        }
        guard let borrowed else { return }
        borrowed.view.frame = root.convert(marker.bounds.intersection(marker.visibleRect), from: marker)
        borrowed.view.mount(pane)
    }
    private func restoreCanvas() {
        guard let loan = borrowed else { return }
        borrowed = nil
        if loan.pane.host === loan.view {
            loan.view.unmount()
            if let previous = loan.previous, previous.window != nil, previous.pane == nil { previous.mount(loan.pane) }
        }
        loan.view.removeFromSuperview()
    }
    private func springLoad(_ tab: UUID?) {
        guard tab != pendingTab else { return }
        hoverTask?.cancel(); hoverTask = nil; pendingTab = tab
        guard let tab, let desktop, let source, let origin = desktop.origin(of: source),
              let dest = desktop.origin(of: .tab(tab)), dest.window.selectedTab != tab else { return }
        let same = origin.window.id == dest.window.id
        let delay: Int
        switch source {
        case .tab:
            delay = SidebarDragPolicy.hoverDelay(returning: tab == origin.tab.id)
        case .pane:
            guard let ms = SidebarDragPolicy.paneHoverDelay(target: tab, source: origin.tab.id,
                selected: dest.window.selectedTab, sameWindow: same) else { return }
            delay = ms
        }
        func activate() {
            guard preview != nil, pendingTab == tab, let point = lastPoint,
                  desktop.origin(of: source) != nil, desktop.origin(of: .tab(tab)) != nil,
                  destination(point).hover == tab else { return }
            if same { previewedTab = tab == origin.tab.id ? nil : tab }
            restoreCanvas()
            desktop.revealForDrop(tab: tab, source: origin.tab.id)
        }
        if delay == 0 { activate() }
        else {
            hoverTask = Task { @MainActor in
                do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
                activate()
            }
        }
    }
    override func mouseUp(with event: NSEvent) {
        guard start != nil, let owner, let source, let desktop else { return }
        let dragging = preview != nil
        let point = (event.window ?? owner).convertPoint(toScreen: event.locationInWindow)
        let hit = dragging ? destination(point) : Hit()
        cancelOperation(nil)
        if let target = hit.target, desktop.drop(source, at: target) {
            if target == .newWindow, let id = desktop.windows.last?.id {
                let visible = NSScreen.screens.first { $0.frame.contains(point) }?.visibleFrame ?? owner.frame
                let size = CGSize(width: min(owner.frame.width,visible.width), height: min(owner.frame.height,visible.height))
                desktop.detachedFrames[id] = CGRect(x: min(max(point.x-160,visible.minX), visible.maxX-size.width),
                                                    y: min(max(point.y+124-size.height,visible.minY), visible.maxY-size.height),
                                                    width: size.width, height: size.height)
            }
            hit.window?.makeKeyAndOrderFront(nil)
        } else if !dragging, bounds.contains(convert(event.locationInWindow, from: nil)) { click?() }
    }
    @objc private func cancelCapture() { cancelOperation(nil) }
    override func cancelOperation(_ sender: Any?) {
        hoverTask?.cancel(); hoverTask = nil; pendingTab = nil; previewedTab = nil
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        (owner as? WorkspaceTrackingWindow)?.release(self)
        for name in [NSWindow.willCloseNotification, NSWindow.didResignKeyNotification] {
            NotificationCenter.default.removeObserver(self, name: name, object: owner)
        }
        NotificationCenter.default.removeObserver(self, name: NSApplication.didResignActiveNotification, object: NSApp)
        if desktop?.trackingGrip === self { desktop?.trackingGrip = nil; desktop?.endDrag() }
        floatingRow?.removeFromSuperview(); floatingRow = nil; downInRow = nil
        tearOffCard?.orderOut(nil); tearOffCard = nil
        restoreCanvas(); badge?.orderOut(nil); badge = nil; badgeTitle = ""
        preview?.orderOut(nil); preview = nil; renderedTarget = nil; owner = nil; source = nil
        start = nil; lastPoint = nil; heldSlot = nil; slotWindow = nil
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil && preview == nil { cancelOperation(nil) }
    }

    private func destination(_ point: NSPoint, previewing: Bool = false) -> Hit {
        guard let desktop, let source, let origin = desktop.origin(of: source) else { return Hit() }
        // A local preview in the active source window needs only app-local
        // z-order. The global WindowServer query can block a full refresh.
        // Always resolve globally before hover selection, transfer or tear-off.
        let localPreview = previewing && NSApp.isActive && owner?.isKeyWindow == true &&
            NSApp.orderedWindows.first(where: { !isOverlay($0) && $0.isVisible && $0.frame.contains(point) }) === owner
        guard let window = localPreview ? owner : WindowHitTesting.window(at: point, ignoring: isOverlay) else {
            guard SidebarDragPolicy.permitsTearOff(available: true,
                onDesktop: NSScreen.screens.contains { $0.visibleFrame.contains(point) },
                overWindow: NSApp.orderedWindows.contains { !isOverlay($0) && $0.isVisible && $0.frame.contains(point) }) else { return Hit() }
            return Hit(target: .newWindow)
        }
        let local = window.convertPoint(fromScreen: point)
        guard let root = window.contentView, root.visibleRect.contains(root.convert(local, from: nil)) else { return Hit() }
        let zones = ZoneView.mounted.allObjects.filter { $0.desktop === desktop && $0.window === window && !$0.isHiddenOrHasHiddenAncestor }
        func visible(_ z: ZoneView) -> CGRect { z.bounds.intersection(z.visibleRect) }
        // Bend's sidebar policy consumes top-left coordinates, with stationary
        // row frames and separate offsets for the animated insertion gap.
        func flip(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: -r.maxY, width: r.width, height: r.height) }
        if let sidebar = zones.first(where: { z in
            if case .sidebar = z.zone { return visible(z).contains(z.convert(local, from: nil)) }; return false
        }), case .sidebar(let wid) = sidebar.zone, let model = desktop.windows.first(where: { $0.id == wid }) {
            // Normalize the primary axis to policy Y. The same transpose converts
            // a policy hit back to a visible rectangle, including displaced rows.
            let horizontal = sidebar.axis == .horizontal
            func orient(_ r: CGRect) -> CGRect {
                horizontal ? CGRect(x: r.minY, y: r.minX, width: r.height, height: r.width) : r
            }
            let rows: [SidebarDragRow] = zones.compactMap { z in
                guard case .row(let id) = z.zone, !visible(z).isEmpty else { return nil }
                guard let tabs = model.workspaces.first(where: { $0.tabs.contains { $0.id == id } })?.tabs else { return nil }
                let frame = orient(flip(z.convert(z.bounds, to: nil))), clip = orient(flip(z.convert(visible(z), to: nil)))
                return SidebarDragRow(id: id, frame: frame, clip: clip, offset: desktop.rowOffset(for: id, in: tabs, stride: frame.height + sidebar.spacing))
            }
            let same = wid == origin.window.id, p = horizontal ? NSPoint(x: -local.y, y: local.x) : NSPoint(x: local.x, y: -local.y)
            let hit: SidebarDragHit?
            switch source {
            case .tab(let id): hit = SidebarDragPolicy.tabPlacement(rows: rows, point: p, source: id)
            case .pane:
                hit = SidebarDragPolicy.panePlacement(rows: rows, point: p, spacing: sidebar.spacing,
                                                       stride: (rows.first?.frame.height ?? 34) + sidebar.spacing,
                                                       held: slotWindow === window ? heldSlot : nil)
            }
            heldSlot = hit?.kind == .join ? nil : hit; slotWindow = window
            let join = hit?.kind == .join ? hit?.id : nil
            let hover: UUID? = if case .tab(let id) = source {
                SidebarDragPolicy.hoverTarget(join: join, source: id, sameWindow: same, selected: model.selectedTab, previewed: previewedTab)
            } else { join }
            let canvas = (join != model.selectedTab && join != origin.tab.id) ? zones.first {
                if case .canvas(wid) = $0.zone { true } else { false }
            } : nil
            if let hit {
                let after = hit.kind == .after
                let rect = flip(orient(hit.frame))
                return Hit(target: hit.kind == .join ? .join(hit.id) : .insert(tab: hit.id, after: after),
                           rect: hit.kind == .join ? window.convertToScreen(rect) : nil,
                           window: window, hover: hover, previewCanvas: canvas, inSidebar: true, marker: sidebar)
            }
            if case .tab = source { return Hit(window: window, hover: hover, inSidebar: true) }
            return Hit(target: model.workspaces.last.map { .workspace($0.id) }, window: window, hover: hover, previewCanvas: canvas, inSidebar: true)
        }
        heldSlot = nil; slotWindow = nil
        let candidates = zones.compactMap { z -> (ZoneView, UUID, CGFloat)? in
            guard case .pane(let id) = z.zone, !visible(z).isEmpty else { return nil }
            let r = visible(z), p = z.convert(local, from: nil)
            return (z,id,hypot(max(r.minX-p.x,p.x-r.maxX,0),max(r.minY-p.y,p.y-r.maxY,0)))
        }
        guard let (z,id,d) = candidates.min(by: { $0.2 < $1.2 }), d <= 8,
              source != .pane(id), let dest = desktop.origin(of: .pane(id)),
              dest.window.selectedTab == dest.tab.id, dest.tab.maximizedPane == nil else { return Hit(window: window) }
        if case .tab = source {
            guard SidebarDragPolicy.canJoinCanvas(source: origin.tab.id, selected: dest.tab.id, zoomed: nil) else { return Hit(window: window) }
            if origin.window.id == dest.window.id { previewedTab = dest.tab.id }
        }
        let p = z.convert(local, from: nil), size = z.bounds.size
        let inside = CGPoint(x: min(max(0,p.x),size.width.nextDown), y: min(max(0,p.y),size.height.nextDown))
        guard let edge = PaneDropEdge.at(inside, in: size) else { return Hit() }
        let side: PaneDropEdge = p.y <= z.headerHeight ? .top : edge
        return Hit(target: .beside(id,side), rect: window.convertToScreen(z.convert(side.preview(in: size).insetBy(dx: 3, dy: 3), to: nil)), window: window, marker: z)
    }
}
