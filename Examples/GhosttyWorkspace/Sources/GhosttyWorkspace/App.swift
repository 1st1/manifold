import AppKit
import Manifold
import SwiftUI
import Termini
import WebKit

@MainActor private final class Model: ObservableObject { @Published var text = "An unsaved draft" }
private struct Editor: View {
    @StateObject private var model = Model()
    var body: some View { TextEditor(text: $model.text) }
}

@MainActor private final class App: NSObject, NSApplicationDelegate {
    private var windows: WorkspaceWindows!
    private let terminal = PaneDescriptor("terminal", title: "Terminal")
    private let draft = PaneDescriptor("editor", title: "Editor")
    private let form = PaneDescriptor("web", title: "Web form")
    func applicationDidFinishLaunching(_ note: Notification) {
        let desktop = WorkspaceDesktop { p in
            switch p.kind {
            case "terminal":
                let shell = TerminiLocalPTYWorkspace()
                let live = LivePane(id: p.id, onClose: { shell.stop() }) {
                    TerminiTerminalView(controller: shell.controller, appearance: .default)
                }
                shell.start()
                return live
            case "web":
                let web = WKWebView()
                web.loadHTMLString("<meta name='color-scheme' content='light dark'><textarea>Unsaved form</textarea>", baseURL: nil)
                return LivePane(id: p.id, view: web)
            default: return LivePane(id: p.id) { Editor() }
            }
        }
        let id = desktop.openWindow(terminal)
        desktop.split(draft, beside: terminal.id)
        let original = desktop.windows[0].selectedTab
        desktop.openTab(form, in: id)
        desktop.select(tab: original)
        windows = WorkspaceWindows(desktop: desktop)
        let main = NSMenu(), app = NSMenu()
        app.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let search = app.addItem(withTitle: "Search Panes…", action: #selector(find), keyEquivalent: "k")
        search.target = self
        main.addItem(withTitle: "Ghostty Workspace", action: nil, keyEquivalent: "").submenu = app
        NSApp.mainMenu = main
        NSApp.activate(ignoringOtherApps: true)
    }
    @objc private func find() { windows.showPalette(title: "Find a pane", providers: [], includePanes: true) }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@MainActor private func verifyLiveShell() async -> Bool {
    let spec = TerminiProcessSpec(executableURL: URL(fileURLWithPath: "/bin/sh"), arguments: ["-i"],
                                  workingDirectoryURL: FileManager.default.temporaryDirectory)
    let shell = TerminiLocalPTYWorkspace(processSpec: spec)
    let terminal = PaneDescriptor("terminal", title: "Shell"), editor = PaneDescriptor("editor", title: "Draft")
    var closes = 0
    let desktop = WorkspaceDesktop { descriptor in
        LivePane(id: descriptor.id, onClose: { closes += 1; shell.stop() }) {
            TerminiTerminalView(controller: shell.controller, appearance: .default)
        }
    }
    _ = desktop.openWindow(terminal); _ = desktop.openWindow(editor)
    let a = LivePaneHost(), b = LivePaneHost()
    let native = [a,b].map { host in
        let win = NSWindow(contentRect: NSRect(x: -9000, y: -9000, width: 600, height: 400),
                           styleMask: .titled, backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false; win.contentView = host; win.orderBack(nil); return win
    }
    defer { shell.stop(); native.forEach { $0.close() } }
    func wait(for marker: String) async -> Bool {
        for _ in 0..<300 {
            if shell.controller.visibleText()?.contains(marker) == true { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        print("Terminal probe timed out awaiting \(marker): \(shell.statusMessage); \(shell.controller.diagnostics()?.summary ?? "no diagnostics"); hosts: \(a.bounds), \(b.bounds); surface: \(String(describing: a.pane?.view.frame ?? b.pane?.view.frame)); screen: \(shell.controller.visibleText() ?? "(no surface)")")
        return false
    }
    let pane = desktop.content(for: terminal)
    a.mount(pane); shell.start()
    shell.send(Data("n=41; printf 'before:%d\\n' $n\n".utf8))
    guard await wait(for: "before:41"), desktop.drop(.pane(terminal.id), at: .beside(editor.id,.left)) else { return false }
    b.mount(desktop.content(for: terminal))
    shell.send(Data("printf 'after:%d\\n' $((n+1))\n".utf8))
    guard await wait(for: "after:42"), a.pane == nil, b.pane === pane, closes == 0 else { return false }
    desktop.close(.pane(terminal.id))
    return closes == 1
}

@main private enum Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        if CommandLine.arguments.contains("--verify") {
            Task { exit(await verifyLiveShell() ? EXIT_SUCCESS : EXIT_FAILURE) }; app.run(); return
        }
        let delegate = App()
        app.setActivationPolicy(.regular); app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
