import AppKit
import SwiftUI
import Testing
@testable import Manifold

@MainActor private func views<T: NSView>(_ type: T.Type, under root: NSView) -> [T] {
    (root as? T).map { [$0] } ?? root.subviews.flatMap { views(type, under: $0) }
}

// These gestures consult AppKit's process-wide window ordering.
@Suite(.serialized) struct ShellGestureTests {
    @Test(arguments: [false, true]) @MainActor func titlebarTabOwnsPressAndRemainsVisibleAfterReorder(join: Bool) throws {
        _ = NSApplication.shared
        let desktop = WorkspaceDesktop { LivePane(id: $0.id, view: NSView()) }
        let wid = desktop.openWindow(.init("draft", title: "First")), first = desktop.windows[0].selectedTab
        desktop.openTab(.init("draft", title: "Second"), in: wid)
        let second = desktop.windows[0].selectedTab
        struct TopStrip: View {
            @ObservedObject var desktop: WorkspaceDesktop
            var body: some View {
                VStack(spacing: 0) {
                    HStack {
                      Color.clear.frame(width: 24,height: 34).workspaceWindowDragHandle()
                      WorkspaceTabs(desktop: desktop, window: desktop.windows[0], axis: .horizontal) { tab, selected in
                        if #available(macOS 26, *) {
                            Text(tab.title).frame(maxWidth: .infinity).frame(height: 34)
                                .glassEffect(selected ? .regular.interactive() : .identity, in: Capsule())
                        } else { Text(tab.title) }
                      }.frame(height: 42).workspaceWindowDragHandle(excludingTabRows: true)
                    }.padding(.leading, 80).frame(height: 52)
                    Spacer()
                }.ignoresSafeArea()
            }
        }
        let window = WorkspaceTrackingWindow(contentRect: .init(x: 0,y: 0,width: 550,height: 320),
            styleMask: [.titled,.fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.titlebarAppearsTransparent = true
        window.isMovable = false
        window.toolbarStyle = .unified; window.toolbar = NSToolbar(identifier: UUID().uuidString)
        let root = NSHostingView(rootView: TopStrip(desktop: desktop))
        window.contentView = root; window.orderBack(nil); window.setFrameOrigin(.init(x: 10,y: -260))
        defer { window.close() }
        root.layoutSubtreeIfNeeded()
        func row(_ id: UUID) throws -> ZoneView {
            try #require(views(ZoneView.self, under: root).first { if case .row(id) = $0.zone { true } else { false } })
        }
        func send(_ kind: NSEvent.EventType, _ point: CGPoint) throws {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: kind, location: point, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)))
        }
        let start = try row(first), target = try row(second)
        let press = start.convert(.init(x: 20,y: start.bounds.midY), to: nil)
        try #require(press.y >= window.contentLayoutRect.maxY)
        let frame = window.frame
        try send(.leftMouseDown, press)
        try #require(window.capturedGrip?.item == .tab(first))
        #expect(!window.isMovable)
        try send(.leftMouseDragged, .init(x: press.x+30,y: press.y-55))
        let end = target.convert(.init(x: join ? target.bounds.midX : target.bounds.maxX-1,y: target.bounds.midY), to: nil)
        try send(.leftMouseDragged,end); try send(.leftMouseUp,end)
        root.layoutSubtreeIfNeeded()
        #expect(window.frame == frame && window.capturedGrip == nil && !window.isMovable)
        #expect(desktop.windows[0].workspaces[0].tabs.map(\.id) == (join ? [second] : [second,first]))
        if join { #expect(desktop.windows[0].current?.pages.count == 2) }
        for id in (join ? [second] : [first,second]) {
            let marker = try row(id)
            #expect(marker.bounds.intersection(marker.visibleRect).height == 34)
        }
        let moveGrip = try #require(views(WindowMoveGrip.self, under: root).first { $0.excludingTabRows })
        let handlePoint = moveGrip.convert(.init(x: moveGrip.bounds.maxX-5,y: moveGrip.bounds.midY), to: nil)
        let order = desktop.windows[0].workspaces[0].tabs.map(\.id)
        try send(.leftMouseDown, handlePoint)
        try send(.leftMouseDragged, .init(x: handlePoint.x + 32, y: handlePoint.y))
        try send(.leftMouseUp, handlePoint)
        #expect(window.frame.minX == frame.minX + 32 && !window.isMovable)
        #expect(desktop.windows[0].workspaces[0].tabs.map(\.id) == order && desktop.dragFeedback == nil)
    }
    @Test(arguments: [false,true]) @MainActor func interactiveRowSeparatesEditorFromDragHandle(horizontal: Bool) throws {
        struct Editor: NSViewRepresentable {
            func makeNSView(context: Context) -> NSTextField { NSTextField(string: "Rename") }
            func updateNSView(_ view: NSTextField, context: Context) {}
        }
        _ = NSApplication.shared
        let desk = WorkspaceDesktop { LivePane(id: $0.id, view: NSView()) }
        let wid = desk.openWindow(.init("note", title: "First")), first = desk.windows[0].selectedTab
        desk.openTab(.init("note", title: "Second"), in: wid)
        let second = desk.windows[0].selectedTab
        let root = NSHostingView(rootView: WorkspaceTabs(desktop: desk, window: desk.windows[0], axis: horizontal ? .horizontal : .vertical) { _, _, handle in
            HStack { Text("Move").frame(width: 50, height: 34).modifier(handle); Editor() }
        })
        let window = WorkspaceTrackingWindow(contentRect: .init(x: 0, y: 0, width: 330, height: 180),
                                            styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = root; window.orderBack(nil)
        window.setFrameOrigin(.init(x: 5, y: -160))
        defer { window.close() }
        root.layoutSubtreeIfNeeded()
        let field = try #require(views(NSTextField.self, under: root).first { $0.stringValue == "Rename" })
        let point = field.convert(.init(x: field.bounds.midX,y: field.bounds.midY), to: root.superview)
        let recipient = try #require(root.hitTest(point))
        #expect(recipient === field || recipient.isDescendant(of: field))
        let grip = try #require(views(Grip.self, under: root).first { $0.item == .tab(first) })
        let down = grip.convert(.init(x: grip.bounds.midX,y: grip.bounds.midY), to: nil)
        let target = try #require(views(ZoneView.self, under: root).first { if case .row(second) = $0.zone { true } else { false } })
        let edge = target.convert(.init(x: horizontal ? target.bounds.maxX-1 : target.bounds.midX,y: horizontal ? target.bounds.midY : target.bounds.maxY-1), to: nil)
        for (type, p) in [(NSEvent.EventType.leftMouseDown, down), (.leftMouseDragged, edge), (.leftMouseUp, edge)] {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)))
        }
        #expect(desk.windows[0].workspaces[0].tabs.map(\.id) == [second, first])
    }
    @Test(arguments: [false, true]) @MainActor func resizeSidebarAndRestoreMaximizedSplit(trailing: Bool) throws {
        struct RightSidebar: View {
            @ObservedObject var desk: WorkspaceDesktop
            var body: some View {
                let model = desk.windows[0]
                HStack(spacing: 0) {
                    WorkspaceCanvas(desktop: desk, window: model) { _, page in Text(page.title) }
                    WorkspaceTabs(desktop: desk, window: model) { tab, _ in Text(tab.title) }
                        .workspaceSidebarWidth(model, desktop: desk, edge: .trailing)
                }
            }
        }
        _ = NSApplication.shared
        let desk = WorkspaceDesktop { LivePane(id: $0.id, view: NSView()) }
        let left = PaneDescriptor("draft", title: "Left"), right = PaneDescriptor("draft", title: "Right")
        let wid = desk.openWindow(left)
        desk.split(right, beside: left.id, edge: .bottom)
        let root = NSHostingView(rootView: trailing ? AnyView(RightSidebar(desk: desk)) : AnyView(WorkspaceShell(desktop: desk, windowID: wid)))
        let window = NSWindow(contentRect: .init(x: 0,y: 0,width: 950,height: 650), styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = root; window.orderBack(nil)
        defer { window.close() }
        root.layoutSubtreeIfNeeded()
        let row = try #require(views(ZoneView.self, under: root).first { if case .sidebar = $0.zone { true } else { false } })
        let edge = row.convert(CGPoint(x: trailing ? 1 : row.bounds.maxX-1,y: row.bounds.midY), to: nil)
        for (kind, dx) in [(NSEvent.EventType.leftMouseDown,0.0), (.leftMouseDragged,200), (.leftMouseUp,100)] {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: kind, location: CGPoint(x: edge.x + (trailing ? -dx : dx),y: edge.y),
                modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)))
            if kind == .leftMouseDragged { #expect(desk.windows[0].sidebarWidth == 400) }
        }
        #expect(desk.windows[0].sidebarWidth == 350)
        let layout = desk.windows[0].current?.layout, live = desk.content(for: right)
        desk.toggleMaximize(pane: left.id)
        root.layoutSubtreeIfNeeded()
        #expect(views(LivePaneHost.self, under: root).count == 1)
        let saved = try #require(WorkspaceDesktop.decode(desk.snapshot()).first)
        #expect(saved.sidebarWidth == 350 && saved.current?.maximizedPane == left.id)
        #expect(saved.current?.layout == layout && saved.current?.focusedPane == left.id)
        desk.toggleMaximize(pane: left.id)
        root.layoutSubtreeIfNeeded()
        #expect(views(LivePaneHost.self, under: root).count == 2)
        #expect(desk.windows[0].current?.layout == layout && desk.content(for: right) === live)
    }
    @Test @MainActor func dragSplitTabOntoDesktop() throws {
        _ = NSApplication.shared
        let desk = WorkspaceDesktop { LivePane(id: $0.id, view: NSView()) }
        let wid = desk.openWindow(PaneDescriptor("draft", title: "Stays"))
        let a = PaneDescriptor("draft", title: "Detach"), b = PaneDescriptor("web", title: "Form")
        desk.openTab(a, in: wid); desk.split(b, beside: a.id)
        let tab = try #require(desk.windows[0].current)
        let presenter = WorkspaceWindows(desktop: desk)
        let window = try #require(NSApp.windows.first { $0.delegate === presenter })
        let screen = try #require(window.screen).visibleFrame
        window.setFrameOrigin(.init(x: screen.maxX-320, y: screen.minY))
        let root = try #require(window.contentView)
        root.layoutSubtreeIfNeeded()
        let grip = try #require(views(Grip.self, under: root).first { $0.item == .tab(tab.id) })
        let original = desk.content(for: b)
        defer { for w in NSApp.windows where w.delegate === presenter { w.close() } }
        let start = grip.convert(.init(x: 12, y: grip.bounds.midY), to: nil)
        let outside = window.convertPoint(fromScreen: .init(x: screen.minX+10, y: screen.midY))
        func send(_ type: NSEvent.EventType, _ at: NSPoint) throws {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)))
        }
        for cancel in [true, false] {
            try send(.leftMouseDown,start); try send(.leftMouseDragged,outside)
            try #require(grip.tearOffCard?.isVisible == true)
            #expect(desk.windows.count == 1)
            if cancel { grip.cancelOperation(nil) } else { try send(.leftMouseUp,outside) }
            #expect(grip.tearOffCard == nil)
        }
        try #require(desk.windows.count == 2)
        let detached = desk.windows[1]
        #expect(detached.current?.id == tab.id && detached.current?.layout == tab.layout)
        #expect(desk.content(for: b) === original && !original.isClosed)
        presenter.bringForward(detached.id)
        #expect(NSApp.windows.contains { $0.delegate === presenter && $0 !== window && $0.isVisible })
    }

    @Test @MainActor func hoverActivatesTabWithoutLosingDraggedPaneOrTab() async throws {
        _ = NSApplication.shared
        for dragTab in [false, true] {
            let desktop = WorkspaceDesktop { LivePane(id: $0.id, view: NSView()) }
            let draft = PaneDescriptor("editor", title: "Draft"), web = PaneDescriptor("web", title: "Web form")
            let wid = desktop.openWindow(draft), original = desktop.windows[0].selectedTab
            desktop.openTab(web, in: wid)
            let target = desktop.windows[0].selectedTab
            desktop.select(tab: original)
            let window = WorkspaceTrackingWindow(contentRect: .init(x: 0, y: 0, width: 940, height: 580),
                                  styleMask: .titled, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            var rendered: WorkspaceDrop?
            func indicator(_ drop: WorkspaceDrop) -> Color { rendered = drop; return .orange }
            let root = NSHostingView(rootView: WorkspaceShell(desktop: desktop, windowID: wid)
                .workspaceDropIndicator { indicator($0) })
            window.contentView = root; window.orderBack(nil)
            window.setFrameOrigin(.init(x: 600, y: -460))
            defer { window.close() }
            root.layoutSubtreeIfNeeded()
            let source: WorkspaceDrag = dragTab ? .tab(original) : .pane(draft.id)
            let grip = try #require(views(Grip.self, under: root).first { $0.item == source })
            let start = grip.convert(.init(x: 10, y: grip.bounds.midY), to: nil)
            func center(_ id: UUID) throws -> NSPoint {
                let zone = try #require(views(ZoneView.self, under: root).first { if case .row(id) = $0.zone { true } else { false } })
                return zone.convert(.init(x: zone.bounds.midX, y: zone.bounds.midY), to: nil)
            }
            func send(_ type: NSEvent.EventType, _ point: NSPoint) throws {
                let event = try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
                window.sendEvent(event)
            }
            if dragTab {
                var edge = try center(target)
                edge.y -= CGFloat(34) / 2 - 1
                try send(.leftMouseDown,start); try send(.leftMouseDragged,edge)
                try #require(desktop.dragFeedback?.target == .insert(tab: target, after: true))
                let row = try #require(grip.floatingRow)
                #expect(row.window === window && !row.isHidden)
                #expect(row.frame.size == grip.bounds.size)
                #expect(grip.preview?.isVisible == false)
                let tabs = desktop.windows[0].workspaces[0].tabs
                let stride: CGFloat = 41
                #expect(desktop.rowOffset(for: target, in: tabs, stride: stride) == -stride)
                try send(.leftMouseUp,edge)
                #expect(desktop.windows[0].workspaces[0].tabs.map(\.id) == [target, original])
                #expect(row.superview == nil && desktop.dragFeedback == nil)
                // Restore the fixture before exercising the hover path below.
                try #require(desktop.drop(source, at: .insert(tab: target, after: false)))
                root.layoutSubtreeIfNeeded()
            }
            try send(.leftMouseDown,start); try send(.leftMouseDragged,try center(target))
            #expect(desktop.windows[0].selectedTab == original)
            grip.cancelOperation(nil)
            try await Task.sleep(for: .milliseconds(520))
            #expect(desktop.windows[0].selectedTab == original && desktop.dragFeedback == nil)

            try send(.leftMouseDown,start); try send(.leftMouseDragged,try center(target))
            try #require(desktop.dragFeedback?.target == .join(target))
            #expect(rendered == .join(target))
            for _ in 0..<50 where desktop.windows[0].selectedTab != target { try await Task.sleep(for: .milliseconds(20)) }
            try #require(desktop.windows[0].selectedTab == target)
            #expect(desktop.windows[0].workspaces[0].tabs.count == 2)
            root.layoutSubtreeIfNeeded()
            // Returning to the source restores its canvas; a second hover opens the
            // target again, without ever releasing the original mouse press.
            try send(.leftMouseDragged,try center(original))
            if dragTab { #expect(desktop.windows[0].selectedTab == target) }
            for _ in 0..<55 where desktop.windows[0].selectedTab != original { try await Task.sleep(for: .milliseconds(20)) }
            try #require(desktop.windows[0].selectedTab == original)
            try send(.leftMouseDragged,try center(target))
            for _ in 0..<50 where desktop.windows[0].selectedTab != target { try await Task.sleep(for: .milliseconds(20)) }
            try #require(desktop.windows[0].selectedTab == target)
            root.layoutSubtreeIfNeeded()
            let dest = try #require(views(ZoneView.self, under: root).first { if case .pane(web.id) = $0.zone { true } else { false } })
            let top = dest.convert(.init(x: dest.bounds.midX, y: 6), to: nil)
            try send(.leftMouseDragged,top)
            #expect(rendered == .beside(web.id, .top))
            try send(.leftMouseUp,top)
            try #require(desktop.windows[0].workspaces[0].tabs.count == 1)
            #expect(desktop.windows[0].current?.layout.paneIDs == [draft.id,web.id])
            #expect(desktop.dragFeedback == nil)
        }
    }

    @Test(arguments: [CGPoint(x: 12, y: 16), CGPoint(x: 150, y: -4)], [false, true])
    @MainActor func dragDraftHeaderAboveWebForm(at dropPoint: CGPoint, fromBottom: Bool) throws {
        _ = NSApplication.shared
        let desktop = WorkspaceDesktop { LivePane(id: $0.id, view: NSView()) }
        let draft = PaneDescriptor("editor", title: "Draft"), form = PaneDescriptor("web", title: "Web form")
        let id = desktop.openWindow(fromBottom ? form : draft)
        if fromBottom { desktop.split(draft, beside: form.id, edge: .bottom) }
        else { desktop.split(form, beside: draft.id) }
        let window = NSWindow(contentRect: .init(x: 20, y: 20, width: 940, height: 580),
                              styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let root = NSHostingView(rootView: WorkspaceShell(desktop: desktop, windowID: id))
        window.contentView = root
        window.orderBack(nil)
        window.setFrameOrigin(.init(x: 10, y: -470))
        defer { window.close() }
        root.layoutSubtreeIfNeeded()
        let grip = try #require(views(Grip.self, under: root).first { $0.item == .pane(draft.id) })
        let zone = try #require(views(ZoneView.self, under: root).first { if case .pane(form.id) = $0.zone { true } else { false } })
        let start = grip.convert(.init(x: 34, y: grip.bounds.midY), to: nil)
        let end = zone.convert(dropPoint, to: nil)
        let hit = root.hitTest(root.superview!.convert(start, from: nil))
        try #require(hit === grip, "Header click reached \(String(describing: hit)) instead of the drag grip.")
        for (kind, point) in [(NSEvent.EventType.leftMouseDown, start), (.leftMouseDragged, end), (.leftMouseUp, end)] {
            let event = try #require(NSEvent.mouseEvent(with: kind, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
            window.sendEvent(event)
        }
        guard case .split(_, .vertical, _, .pane(draft.id), .pane(form.id), _) = desktop.windows[0].current?.layout else {
            Issue.record("The draft should be above the web form."); return
        }
    }

    @Test @MainActor func nativeDragCancelAndCrossWindowDrop() async throws {
        _ = NSApplication.shared
        let desktop = WorkspaceDesktop { LivePane(id: $0.id, view: NSView()) }
        let from = PaneDescriptor("editor", title: "Draft"), to = PaneDescriptor("web", title: "Form")
        let first = desktop.openWindow(from), second = desktop.openWindow(to)
        struct CustomHeaderField: NSViewRepresentable {
            func makeNSView(context: Context) -> NSTextField { NSTextField(string: "Editable") }
            func updateNSView(_ view: NSTextField, context: Context) {}
        }
        let windows = [first, second].enumerated().map { index, id in
            let window = NSWindow(contentRect: .init(x: -9500+index*900, y: -9000, width: 800, height: 520),
                                  styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let model = desktop.windows[index]
            window.contentView = NSHostingView(rootView: WorkspaceCanvas(desktop: desktop, window: model) { tab, page in
                HStack {
                    Text(page.title).frame(width: 80).paneDragHandle(page, desktop: desktop)
                    CustomHeaderField()
                    PaneActions(page, tab: tab, desktop: desktop)
                }
            })
            window.orderBack(nil)
            window.setFrameOrigin(NSPoint(x: index == 0 ? -750 : 250, y: -510))
            window.contentView?.layoutSubtreeIfNeeded()
            return window
        }
        defer { windows.forEach { $0.close() } }
        let source = try #require(windows[0].contentView), destination = try #require(windows[1].contentView)
        let grip = try #require(views(Grip.self, under: source).first { $0.item == .pane(from.id) })
        let field = try #require(views(NSTextField.self, under: source).first { $0.stringValue == "Editable" })
        let fieldPoint = field.convert(NSPoint(x: field.bounds.midX, y: field.bounds.midY), to: source.superview)
        let hit = try #require(source.hitTest(fieldPoint))
        #expect(hit === field || hit.isDescendant(of: field), "Hit: \(hit), field: \(field)")
        let zone = try #require(views(ZoneView.self, under: destination).first { if case .pane(to.id) = $0.zone { true } else { false } })
        let down = grip.convert(.init(x: 4, y: 4), to: nil)
        let screen = windows[1].convertPoint(toScreen: zone.convert(.init(x: zone.bounds.midX, y: 4), to: nil))
        let end = windows[0].convertPoint(fromScreen: screen)
        try #require(WindowHitTesting.window(at: screen, ignoring: { _ in false }) === windows[1],
                     "drop point \(screen), destination \(windows[1].frame), marker \(zone.bounds), ordered \(NSApp.orderedWindows.map { $0.frame })")
        func event(_ type: NSEvent.EventType, _ point: NSPoint) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                windowNumber: windows[0].windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        }
        let live = desktop.content(for: from)
        grip.mouseDown(with: try event(.leftMouseDown, down)); grip.mouseDragged(with: try event(.leftMouseDragged, end))
        grip.cancelOperation(nil); grip.mouseUp(with: try event(.leftMouseUp, end))
        #expect(desktop.windows.count == 2)
        grip.mouseDown(with: try event(.leftMouseDown, down)); grip.mouseDragged(with: try event(.leftMouseDragged, end))
        grip.mouseUp(with: try event(.leftMouseUp, end))
        try #require(desktop.windows.count == 1)
        #expect(desktop.windows[0].current?.layout.paneIDs == [from.id, to.id])
        #expect(desktop.content(for: from) === live && !live.isClosed)
    }
}
