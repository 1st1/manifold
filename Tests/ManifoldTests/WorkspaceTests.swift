import AppKit
import Manifold
import Testing

@Test @MainActor func sidebarPaneMergeUsesFocusedLeafAndTabMergeKeepsTree() throws {
    let desktop = WorkspaceDesktop { LivePane(id: $0.id, view: NSView()) }
    let left = PaneDescriptor("draft", title: "First"), right = PaneDescriptor("draft", title: "Second")
    let one = PaneDescriptor("web", title: "A"), two = PaneDescriptor("web", title: "B")
    let w = desktop.openWindow(left), original = desktop.windows[0].selectedTab
    desktop.split(right, beside: left.id, edge: .bottom)
    desktop.openTab(one, in: w); desktop.split(two, beside: one.id, edge: .bottom)
    let target = desktop.windows[0].selectedTab
    #expect(desktop.drop(.pane(right.id), at: .join(target)))
    guard case .split(_, .vertical, _, .pane(one.id), .split(_, .horizontal, _, .pane(two.id), .pane(right.id), _), _) = desktop.windows[0].current?.layout else {
        Issue.record("The dragged pane must land to the right of the focused leaf"); return
    }
    let tree = try #require(desktop.windows[0].current?.layout)
    #expect(desktop.drop(.tab(target), at: .join(original)))
    guard case .split(_, .horizontal, _, .pane(left.id), let joined, _) = desktop.windows[0].current?.layout else {
        Issue.record("The dragged tab must land as one branch"); return
    }
    #expect(joined == tree)
}

@Test @MainActor func workspaceTransferRestoreAndClose() throws {
    var closes: [UUID] = []
    let desktop = WorkspaceDesktop { d in LivePane(id: d.id, view: NSView()) { closes.append(d.id) } }
    let editor = PaneDescriptor("editor", title: "Draft", payload: Data([4, 2]))
    let terminal = PaneDescriptor("terminal", title: "Shell"), web = PaneDescriptor("web", title: "Form")
    let a = desktop.openWindow(editor), b = desktop.openWindow(web)
    desktop.split(terminal, beside: editor.id)
    let live = desktop.content(for: terminal)
    let original = try #require(desktop.windows.first?.current)
    let right = try #require(desktop.windows.last?.current)
    #expect(!desktop.drop(.tab(original.id), at: .beside(terminal.id, .left)))
    #expect(desktop.windows[0].current?.layout == original.layout)
    #expect(desktop.drop(.pane(terminal.id), at: .beside(web.id, .bottom)))
    #expect(desktop.content(for: terminal) === live)
    #expect(desktop.windows[0].current?.layout.paneIDs == [editor.id])
    #expect(desktop.windows[1].current?.layout.paneIDs == [web.id, terminal.id])
    #expect(desktop.windows[1].current?.focusedPane == terminal.id)
    #expect(desktop.drop(.tab(original.id), at: .insert(tab: right.id, after: false)))
    #expect(desktop.windows.map(\.id) == [b] && !desktop.windows.contains { $0.id == a })
    #expect(desktop.windows[0].workspaces[0].tabs.map(\.id) == [original.id, right.id])
    #expect(desktop.drop(.tab(original.id), at: .join(right.id)))
    #expect(desktop.drop(.pane(terminal.id), at: .newWindow))
    let decoded = try WorkspaceDesktop.decode(desktop.snapshot())
    #expect(decoded.count == 2 && decoded.allSatisfy(\.isValid))
    #expect(decoded[0].current?.pages.first { $0.id == editor.id }?.payload == editor.payload)
    #expect(decoded[1].current?.focusedPane == terminal.id)
    #expect(closes.isEmpty)
    desktop.close(.pane(terminal.id))
    #expect(closes == [terminal.id] && desktop.windows.count == 1)
    #expect(live.isClosed)
}
