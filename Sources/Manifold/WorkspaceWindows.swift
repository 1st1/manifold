import AppKit
import Combine
import SwiftUI

/// Standalone window/sidebar presentation for apps without existing window chrome.
@MainActor public final class WorkspaceWindows: NSObject, NSWindowDelegate {
    public let desktop: WorkspaceDesktop
    public let palette: SearchPalette
    private var native: [UUID: NSWindow] = [:]
    private var observation: AnyCancellable?
    private let content: (UUID) -> AnyView
    private let configure: (NSWindow) -> Void
    public var activeID: UUID? {
        let main = NSApp.mainWindow
        return native.first(where: { $0.value === main })?.key ?? desktop.windows.first?.id
    }
    public convenience init(desktop: WorkspaceDesktop) {
        self.init(desktop: desktop) { WorkspaceShell(desktop: desktop, windowID: $0) }
    }
    public init<Content: View>(desktop: WorkspaceDesktop, palette: SearchPalette = SearchPalette(), configure: @escaping (NSWindow) -> Void = { _ in },
                               @ViewBuilder content: @escaping (UUID) -> Content) {
        self.desktop = desktop; self.palette = palette; self.content = { AnyView(content($0)) }; self.configure = configure
        super.init()
        // Published sends before the new value is installed. Reconcile after the
        // atomic edit, constructing destination hosts before closing old windows.
        observation = desktop.$windows.sink { [weak self] _ in
            Task { @MainActor in self?.synchronize() }
        }
        synchronize()
    }
    public func bringForward(_ id: UUID) {
        synchronize()
        native[id]?.makeKeyAndOrderFront(nil)
    }
    private func synchronize() {
        for model in desktop.windows {
            let title = model.current?.title ?? "Workspace"
            if let window = native[model.id] { window.title = title; continue }
            let visible = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1420, height: 880)
            let rect = NSRect(x: 0, y: 0, width: min(1420, visible.width), height: min(880, visible.height))
            let window = WorkspaceTrackingWindow(contentRect: rect, styleMask: [.titled, .closable, .resizable, .miniaturizable],
                                  backing: .buffered, defer: false)
            window.title = title; window.isReleasedWhenClosed = false; window.delegate = self
            window.minSize = NSSize(width: 780, height: 500)
            configure(window)
            window.center()
            if let previous = NSApp.mainWindow {
                window.cascadeTopLeft(from: .init(x: previous.frame.minX+24, y: previous.frame.maxY-24))
            }
            window.contentView = NSHostingView(rootView: content(model.id))
            native[model.id] = window
            if let frame = desktop.detachedFrames.removeValue(forKey: model.id) { window.setFrame(frame, display: false) }
            window.makeKeyAndOrderFront(nil)
        }
        let active = Set(desktop.windows.map(\.id))
        for id in Array(native.keys) where !active.contains(id) {
            let window = native.removeValue(forKey: id); window?.delegate = nil; window?.close()
        }
    }
    public func windowWillEnterFullScreen(_ note: Notification) { (note.object as? NSWindow)?.toolbar?.isVisible = false }
    public func windowDidExitFullScreen(_ note: Notification) { (note.object as? NSWindow)?.toolbar?.isVisible = true }
    public func windowDidFailToEnterFullScreen(_ window: NSWindow) { window.toolbar?.isVisible = true }
    public func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, let id = native.first(where: { $0.value === window })?.key else { return }
        native.removeValue(forKey: id)
        desktop.closeWindow(id)
    }
    /// Pane search is window-scoped; applications choose other providers and their scope.
    public func showPalette(title: String, providers: [SearchProvider], includePanes: Bool = false) {
        guard let id = activeID, let window = native[id], let original = desktop.windows.first(where: { $0.id == id })?.current else { return }
        let panes = SearchProvider { [weak self] query in
            guard let self, let model = desktop.windows.first(where: { $0.id == id }) else { return [] }
            return model.workspaces.flatMap(\.tabs).flatMap { tab in
                tab.pages.compactMap { p -> SearchHit? in
                    guard PaletteMatching.matches(query, title: p.title, detail: tab.title + " " + p.kind) else { return nil }
                    return SearchHit(id: "pane:\(p.id)", title: p.title, detail: "\(tab.title) · \(p.kind)", symbol: "rectangle.split.2x1") { [weak self] in
                        self?.desktop.focus(pane: p.id)
                        Task { @MainActor in self?.desktop.content(for: p).focus() }
                    }
                }
            }
        }
        palette.show(in: window, title: title, providers: providers + (includePanes ? [panes] : [])) { [weak self] in
            guard let tab = self?.desktop.windows.first(where: { $0.id == id })?.current else { return false }
            return tab.id == original.id && tab.focusedPane == original.focusedPane
        }
    }
}
