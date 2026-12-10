import AppKit
import SwiftUI

/// AppKit placement shared by simple pane hosts and consumers with their own chrome.
@MainActor
public enum PaneMount {
    public static func attach(_ view: NSView, to host: NSView, below sibling: NSView? = nil,
                              preservingFocus: Bool = true) {
        guard view.superview !== host else { return }
        let responder = preservingFocus ? focusedView(in: view) : nil
        host.addSubview(view, positioned: .below, relativeTo: sibling)
        if let responder, belongs(responder, to: view) { host.window?.makeFirstResponder(responder) }
    }

    public static func detach(_ view: NSView, from host: NSView) {
        if view.superview === host { view.removeFromSuperview() }
    }

    fileprivate static func belongs(_ candidate: NSView, to view: NSView) -> Bool {
        candidate === view || candidate.isDescendant(of: view)
    }

    fileprivate static func focusedView(in view: NSView) -> NSView? {
        guard let responder = view.window?.firstResponder as? NSView else { return nil }
        // An NSTextField borrows the window's field editor. Restore the field
        // rather than carrying an editor owned by the previous window across.
        if let editor = responder as? NSTextView, editor.isFieldEditor,
           let field = editor.delegate as? NSView, belongs(field, to: view) { return field }
        return belongs(responder, to: view) ? responder : nil
    }
}

/// The consumer retains this object while its pane is alive, including while unmounted.
@MainActor
public final class LivePane: Identifiable {
    public let id: UUID
    public let view: NSView
    public private(set) var isClosed = false
    public private(set) weak var host: LivePaneHost?
    private weak var focusTarget: NSView?
    private var onClose: (() -> Void)?

    public init(id: UUID = UUID(), view: NSView, onClose: (() -> Void)? = nil) {
        self.id = id
        self.view = view
        self.onClose = onClose
    }

    public convenience init<Content: View>(id: UUID = UUID(), onClose: (() -> Void)? = nil,
                                           @ViewBuilder content: () -> Content) {
        let view = NSHostingView(rootView: content())
        view.safeAreaRegions = []
        self.init(id: id, view: view, onClose: onClose)
    }

    fileprivate func mount(in destination: LivePaneHost) {
        guard !isClosed, host !== destination else { return }
        if let old = host { old.unmount() }
        destination.unmount()
        host = destination
        destination.pane = self
        view.frame = destination.bounds
        view.autoresizingMask = [.width, .height]
        PaneMount.attach(view, to: destination)
        if focusTarget != nil { focus() }
    }

    fileprivate func leave(_ source: LivePaneHost) {
        guard host === source else { return }
        focusTarget = PaneMount.focusedView(in: view)
        host = nil
        PaneMount.detach(view, from: source)
    }

    @discardableResult public func focus() -> Bool {
        guard !isClosed, let window = host?.window else { return false }
        if let target = focusTarget, PaneMount.belongs(target, to: view),
           window.makeFirstResponder(target) { return true }
        return window.makeFirstResponder(view)
    }

    fileprivate func restoreFocusIfNeeded() {
        if focusTarget != nil { focus() }
    }

    public func close() {
        guard !isClosed else { return }
        isClosed = true
        host?.unmount()
        let action = onClose
        onClose = nil
        action?()
    }
}

/// A replaceable mounting site. Removing its content is not a request to close the pane.
@MainActor
public final class LivePaneHost: NSView {
    public fileprivate(set) var pane: LivePane?
    public func mount(_ pane: LivePane) { pane.mount(in: self) }
    public func unmount() {
        pane?.leave(self)
        pane = nil
    }
    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { pane?.restoreFocusIfNeeded() }
    }
}
