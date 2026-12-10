# Your first workspace

Start with the high-level window presenter when you want a complete macOS workspace. It supplies native windows and a minimal unstyled workspace; your app supplies the views that go inside them.

## Add the package

Manifold supports macOS 14 and later. During local development, keep your app and the `manifold` checkout side by side.

Add `.package(path: "../manifold")` to your package dependencies and `.product(name: "Manifold", package: "manifold")` to your app target.

## Present two panes

Keep a [[Sources/Manifold/WorkspaceWindows.swift#WorkspaceWindows|window presenter]] alive for the lifetime of the workspace. The example below is an application delegate for an AppKit app; the editor is SwiftUI and the preview is a native WebKit view.

```swift
import AppKit
import SwiftUI
import WebKit
import Manifold

private final class Draft: ObservableObject { @Published var text = "" }
private struct Editor: View {
    @StateObject private var draft = Draft()
    var body: some View { TextEditor(text: $draft.text).padding() }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var windows: WorkspaceWindows!

    func applicationDidFinishLaunching(_ note: Notification) {
        let desktop = WorkspaceDesktop { page in
            if page.kind == "web" {
                let web = WKWebView()
                web.loadHTMLString("<textarea>Live form</textarea>", baseURL: nil)
                return LivePane(id: page.id, view: web)
            }
            return LivePane(id: page.id) { Editor() }
        }
        let draft = PaneDescriptor("editor", title: "Draft")
        desktop.openWindow(draft)
        desktop.split(PaneDescriptor("web", title: "Preview"), beside: draft.id)
        windows = WorkspaceWindows(desktop: desktop)
    }
}
```

Each [[Sources/Manifold/WorkspaceDesktop.swift#PaneDescriptor|pane descriptor]] has an ID. Return that same ID from the factory: the desktop uses it to find the existing live editor or web view after a move. Drag the editor's header to the top edge of the preview to stack the same two panes vertically.

## Choose how much chrome to adopt

Use the presenter's content builder to supply a SwiftUI composition per window, or embed the same primitives in a window you own. [[api|The API guide]] shows how to keep custom titlebar controls separate from the drag handle.

For Bend’s dark glass appearance, copy [[Examples/BendChrome/BendWorkspace.swift#BendWorkspace|the example composition]] and its [[Examples/BendChrome/Glass.swift|material helpers]]. Row selection, pane movement, maximize, and resize are supplied by Manifold.

For solid colors and square headers, start with [[Examples/FieldNotes/PaperWorkspace.swift#PaperWorkspace|Field Notes]]. Run `swift run field-notes` to try the editable notebook.
