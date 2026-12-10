import AppKit
import Manifold
import SwiftUI

private typealias ViewState<Value> = SwiftUI.State<Value>
private struct Entry: View {
    @ViewState var text: String
    var body: some View {
        TextEditor(text: $text).font(.system(size: 17, design: .serif))
            .scrollContentBackground(.hidden).padding(16).foregroundStyle(Paper.cover)
            .background(Paper.sheet).preferredColorScheme(.light)
    }
}

@MainActor private final class Notebook: NSObject, NSApplicationDelegate {
    private var presenter: WorkspaceWindows?
    func applicationDidFinishLaunching(_ notification: Notification) {
        let desktop = WorkspaceDesktop { page in
            let seed = page.payload.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            return LivePane(id: page.id) { Entry(text: seed) }
        }
        func entry(_ name: String, _ text: String) -> PaneDescriptor {
            .init("note", title: name, payload: Data(text.utf8))
        }
        let survey = entry("Ridge survey", "West ridge, 07:40\n\nMist below the tree line. The first swifts appeared just after sunrise.")
        let id = desktop.openWindow(survey), first = desktop.windows[0].selectedTab
        desktop.split(entry("Specimens", "01   Silver birch\n02   Lichen on slate\n03   Pressed fern"), beside: survey.id)
        desktop.openTab(entry("Trail log", "Return by the north trail before dusk."), in: id)
        desktop.select(tab: first)
        presenter = WorkspaceWindows(desktop: desktop) { PaperWorkspace(desktop: desktop, windowID: $0) }
        let menu = NSMenu(), app = NSMenu(), edit = NSMenu()
        menu.addItem(withTitle: "Field Notes", action: nil, keyEquivalent: "").submenu = app
        app.addItem(withTitle: "Quit Field Notes", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
        for (title, key) in [("Cut","x"), ("Copy","c"), ("Paste","v"), ("Select All","a")] {
            edit.addItem(withTitle: title, action: NSSelectorFromString(key == "a" ? "selectAll:" : "\(title.lowercased()):"), keyEquivalent: key)
        }
        NSApp.mainMenu = menu; NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main private enum Main {
    @MainActor static func main() {
        let app = NSApplication.shared, notebook = Notebook()
        app.setActivationPolicy(.regular); app.delegate = notebook
        withExtendedLifetime(notebook) { app.run() }
    }
}
