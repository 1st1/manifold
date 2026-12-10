import AppKit
import Manifold
import SwiftUI
import Testing
import WebKit

private struct Draft: View {
    final class DraftModel: ObservableObject { @Published var text = "" }
    @StateObject private var model = DraftModel()
    let changed: (String) -> Void
    var body: some View { TextEditor(text: $model.text).onReceive(model.$text, perform: changed) }
}

@MainActor private func editor(in view: NSView) -> NSTextView? {
    if let text = view as? NSTextView { return text }
    for child in view.subviews {
        if let text = editor(in: child) { return text }
    }
    return nil
}

@Test @MainActor func moveLiveEditorAndWebFormAcrossWindows() async throws {
    _ = NSApplication.shared
    let first = LivePaneHost(), second = LivePaneHost()
    let windows = [first, second].map { host in
        let window = NSWindow(contentRect: NSRect(x: -8000, y: -8000, width: 500, height: 300),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        return window
    }
    defer { for window in windows { window.close() } }
    var closed = 0
    var modelText = ""
    let draft = LivePane(onClose: { closed += 1 }) { Draft { modelText = $0 } }
    let web = WKWebView()
    let document = LivePane(view: web, onClose: { closed += 1 })
    first.mount(draft)
    second.mount(document)
    web.loadHTMLString("<textarea id='draft'></textarea>", baseURL: nil)
    for _ in 0..<200 {
        first.layoutSubtreeIfNeeded()
        if editor(in: draft.view) != nil,
           (try? await web.evaluateJavaScript("!!document.getElementById('draft')")) as? Bool == true { break }
        try await Task.sleep(for: .milliseconds(20))
    }
    let text = try #require(editor(in: draft.view))
    #expect(windows[0].makeFirstResponder(text))
    text.insertText("unfinished draft", replacementRange: NSRange(location: 0, length: 0))
    for _ in 0..<100 where modelText != "unfinished draft" { try await Task.sleep(for: .milliseconds(10)) }
    try #require(modelText == "unfinished draft")
    _ = try await web.evaluateJavaScript("draft.value='unsent'; window.moveToken='same document'")
    #expect(windows[1].makeFirstResponder(web))
    let webFocus = try #require(windows[1].firstResponder)

    // Moving one pane displaces, but does not close, the other's content.
    first.mount(document)
    second.mount(draft)
    // Let both newly attached hosting trees finish their AppKit/SwiftUI updates.
    for window in windows { window.contentView?.layoutSubtreeIfNeeded() }
    #expect(try await web.evaluateJavaScript("draft.value + '/' + moveToken") as? String == "unsent/same document")
    #expect(windows[0].firstResponder === webFocus)
    #expect(windows[1].firstResponder === text)
    #expect(editor(in: draft.view) === text)
    #expect(text.string == "unfinished draft")
    #expect(modelText == "unfinished draft")
    #expect(closed == 0)
    // A stale host must not remove the document from its new window.
    PaneMount.detach(web, from: second)
    #expect(web.superview === first)
    first.unmount()
    #expect(document.host == nil && closed == 0)
    first.mount(document)
    document.close()
    document.close()
    first.mount(document)
    #expect(closed == 1 && first.pane == nil && web.superview == nil)
    #expect(second.pane === draft)
}
