import AppKit
import Manifold
import SwiftUI
import WebKit

@MainActor private final class Draft: ObservableObject {
    @Published var text = ""
}
private struct Editor: View {
    @ObservedObject var draft: Draft
    let title: String
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label("NOTEBOOK", systemImage: "book.closed")
                .font(.system(size: 10, weight: .semibold)).tracking(1.4).foregroundStyle(.secondary)
            Text(title).font(.system(size: 27, weight: .medium, design: .serif))
                .padding(.top, 7).padding(.bottom, 14)
            Rectangle().fill(.separator).frame(height: 1)
            ZStack(alignment: .topLeading) {
                TextEditor(text: $draft.text).font(.system(size: 14))
                    .scrollContentBackground(.hidden).accessibilityLabel("Note text")
                if draft.text.isEmpty {
                    Text("Start writing here…").font(.system(size: 14)).foregroundStyle(.tertiary)
                        .padding(.leading, 5).allowsHitTesting(false).accessibilityHidden(true)
                }
            }.padding(.top, 14)
            HStack {
                Text("Working draft")
                Spacer()
                let count = draft.text.split(whereSeparator: \.isWhitespace).count
                Text("\(count) \(count == 1 ? "word" : "words")").monospacedDigit()
            }.font(.caption).foregroundStyle(.secondary).padding(.top, 8)
        }.padding(22).background(Color(nsColor: .textBackgroundColor))
    }
}

@MainActor private final class Demo: NSObject, NSApplicationDelegate {
    private let archive = URL.applicationSupportDirectory.appending(path: "Manifold Demo/layout.json")
    private let preview = CommandLine.arguments.contains("--preview")
    private var drafts: [UUID: Draft] = [:]
    private var desktop: WorkspaceDesktop!
    private var presenter: WorkspaceWindows!
    private let settings = BendWorkspace.Settings()
    private static let form = """
        <!doctype html><html lang="en"><meta charset="utf-8"><meta name="color-scheme" content="light dark">
        <style>
        *{box-sizing:border-box} body{margin:0;padding:24px;font:14px/1.5 system-ui;color:CanvasText;background:Canvas}
        .eyebrow,label,legend{font:600 10px/1.5 system-ui;letter-spacing:.12em;text-transform:uppercase;color:GrayText}
        h1{font:500 28px Georgia,serif;margin:7px 0 6px} p{color:GrayText;margin:0 0 22px}
        textarea{display:block;width:100%;margin:6px 0 18px;padding:10px;font:inherit;color:inherit;resize:vertical;
        background:color-mix(in srgb,CanvasText 3%,Canvas);border:1px solid color-mix(in srgb,CanvasText 20%,Canvas);border-radius:7px}
        fieldset{margin:0;padding:0;border:0} fieldset label{display:block;font:inherit;color:inherit;text-transform:none;letter-spacing:0;margin:7px 0}
        input{accent-color:teal}
        </style><body><div class="eyebrow">Project sheet</div><h1>Workbench brief</h1>
        <p>Use this form alongside your working notes.</p>
        <label for="goal">Goal</label><textarea id="goal" rows="3" placeholder="What do you want to explore?"></textarea>
        <fieldset><legend>Try the workspace</legend>
        <label><input type="checkbox"> Write a note in the editor</label>
        <label><input type="checkbox"> Move a pane to another tab</label>
        <label><input type="checkbox"> Find your note with ⌘K</label></fieldset></body></html>
        """
    func applicationDidFinishLaunching(_ note: Notification) {
        let restored = preview ? [] : (try? Data(contentsOf: archive)).flatMap { try? WorkspaceDesktop.decode($0) } ?? []
        desktop = WorkspaceDesktop(windows: restored) { [weak self] page in
            if page.kind == "web" {
                let web = WKWebView()
                web.loadHTMLString(Self.form, baseURL: nil)
                return LivePane(id: page.id, view: web)
            }
            let draft = Draft(); self?.drafts[page.id] = draft
            return LivePane(id: page.id, onClose: { [weak self] in self?.drafts[page.id] = nil }) { Editor(draft: draft, title: page.title) }
        }
        if restored.isEmpty {
            let editor = PaneDescriptor("editor", title: "Draft")
            let id = desktop.openWindow(editor)
            desktop.split(PaneDescriptor("web", title: "Web form"), beside: editor.id)
            desktop.openTab(PaneDescriptor("editor", title: "Notes"), in: id)
            desktop.select(tab: desktop.windows[0].workspaces[0].tabs[0].id)
        }
        let workspaceDesktop: WorkspaceDesktop = desktop
        presenter = WorkspaceWindows(desktop: workspaceDesktop, palette: SearchPalette(surface: PaletteSurface(backgroundView: popupBackdrop)),
                                     configure: BendWorkspace.configure) { [weak self, settings] id in
            BendWorkspace(desktop: workspaceDesktop, settings: settings, windowID: id, search: { self?.presenter.bringForward(id); self?.search() },
                          add: { self?.desktop.openTab(.init("editor", title: "Draft"), in: id) }).ignoresSafeArea()
        }
        let menu = NSMenu(), appMenu = NSMenu(), workspace = NSMenu(title: "Workspace")
        appMenu.addItem(withTitle: "Quit Manifold Demo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(withTitle: "Manifold Demo", action: nil, keyEquivalent: "").submenu = appMenu
        menu.addItem(withTitle: "Workspace", action: nil, keyEquivalent: "").submenu = workspace
        let positions = NSMenu(title: "Tab Placement")
        workspace.addItem(withTitle: positions.title, action: nil, keyEquivalent: "").submenu = positions
        for position in BendWorkspace.Placement.allCases {
            let item = positions.addItem(withTitle: position.rawValue, action: #selector(placeTabs(_:)), keyEquivalent: "")
            item.representedObject = position.rawValue; item.target = self
        }
        for (title, action, key, mods) in actions {
            let item = workspace.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = mods; item.target = self
        }
        for (title, action, key, mods) in [
            ("Command Palette…", #selector(commands), "p", NSEvent.ModifierFlags([.command,.shift])),
            ("Search Workspace…", #selector(search), "k", .command)
        ] {
            let item = workspace.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = mods; item.target = self
        }
        NSApp.mainMenu = menu
        NSApp.activate(ignoringOtherApps: true)
    }
    private var actions: [(String, Selector, String, NSEvent.ModifierFlags)] { [
        ("New Window", #selector(newWindow), "n", .command),
        ("New Editor Tab", #selector(newTab), "t", .command),
        ("Split with Web Form", #selector(split), "d", .command),
        ("Detach Pane to Window", #selector(detach), "m", [.command,.shift]),
        ("Close Focused Pane", #selector(closePane), "w", .command)
    ] }
    private var focused: UUID? {
        desktop.windows.first(where: { $0.id == presenter.activeID })?.current?.focusedPane
    }
    @objc private func newWindow() { presenter.bringForward(desktop.openWindow(.init("editor", title: "Draft"))) }
    @objc private func newTab() { if let id = presenter.activeID { desktop.openTab(.init("editor", title: "Draft"), in: id) } }
    @objc private func split() { if let focused { desktop.split(.init("web", title: "Web form"), beside: focused) } }
    @objc private func detach() { if let focused { _ = desktop.drop(.pane(focused), at: .newWindow) } }
    @objc private func closePane() { if let focused { desktop.close(.pane(focused)) } }
    @objc private func placeTabs(_ sender: NSMenuItem) {
        if let value = sender.representedObject as? String, let placement = BendWorkspace.Placement(rawValue: value) {
            settings.placement = placement
        }
    }
    private var commandSource: SearchProvider {
        SearchProvider { [weak self] query in
            guard let self else { return [] }
            let positions = BendWorkspace.Placement.allCases.filter { PaletteMatching.matches(query, title: $0.command, detail: "Tab placement") }
            return positions.map { position in
                SearchHit(id: "tabs:\(position.rawValue)", title: position.command, detail: "Tab placement", symbol: "rectangle.3.group", score: 10) { [settings] in settings.placement = position }
            } + actions.filter { PaletteMatching.matches(query, title: $0.0, detail: "") }.map { title, action, key, mods in
                SearchHit(id: "action:"+NSStringFromSelector(action), title: title, detail: "Workspace action",
                          symbol: "command", shortcut: (mods.contains(.shift) ? "⇧⌘" : "⌘")+key.uppercased(), score: 10) { [weak self] in
                    guard let self else { return }; NSApp.sendAction(action, to: self, from: nil)
                }
            }
        }
    }
    @objc private func commands() { presenter.showPalette(title: "Search commands", providers: [commandSource]) }
    @objc private func search() {
        let draftText = SearchProvider { [weak self] query in
            guard let self, !query.isEmpty,
                  let window = desktop.windows.first(where: { $0.id == presenter.activeID }) else { return [] }
            return window.workspaces.flatMap(\.tabs).flatMap(\.pages).compactMap { page in
                guard let text = drafts[page.id]?.text, text.localizedCaseInsensitiveContains(query) else { return nil }
                return SearchHit(id: "pane:\(page.id)", title: page.title, detail: String(text.prefix(100)), symbol: "pencil", score: 20) { [weak self] in
                    self?.desktop.focus(pane: page.id)
                }
            }
        }
        presenter.showPalette(title: "Search commands, panes and draft text", providers: [commandSource, draftText], includePanes: true)
    }
    func applicationWillTerminate(_ note: Notification) {
        guard !preview else { return }
        do {
            try FileManager.default.createDirectory(at: archive.deletingLastPathComponent(), withIntermediateDirectories: true)
            try desktop.snapshot().write(to: archive, options: .atomic)
        } catch { NSLog("Could not save demo layout: %@", error.localizedDescription) }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main private enum Main {
    @MainActor static func main() {
        let app = NSApplication.shared, demo = Demo()
        app.setActivationPolicy(.regular); app.delegate = demo
        withExtendedLifetime(demo) { app.run() }
    }
}
