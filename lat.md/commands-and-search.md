# Commands and workspace search

Use one palette for actions and another for discovery, or combine them. Manifold presents the results and handles selection; your app decides what can be searched and what choosing a result does.

## Add a command

A [[Sources/Manifold/FusionSearch.swift#SearchProvider|provider]] receives the current query and returns hits. A command hit needs a stable ID, a title and a closure. This example opens a new editor in the window that invoked the palette.

```swift
@MainActor
func showActions(_ windows: WorkspaceWindows) {
    guard let id = windows.activeID else { return }
    let desktop = windows.desktop
    let actions = SearchProvider { query in
        let title = "New editor tab"
        guard PaletteMatching.matches(query, title: title, detail: "Workspace action") else {
            return []
        }
        return [SearchHit(id: "action:new-editor", title: title, symbol: "plus") {
            desktop.openTab(PaneDescriptor("editor", title: "Draft"), in: id)
        }]
    }
    windows.showPalette(title: "Search actions", providers: [actions])
}
```

Wire this function to an app menu command or sidebar button. The demo binds the command palette to **⌘⇧P**; the framework does not claim a global shortcut. Arrow keys change the selection, Return runs the selected action, and Escape dismisses the panel.

## Search more than one source

Use `includePanes: true` when calling [[Sources/Manifold/WorkspaceWindows.swift#WorkspaceWindows#showPalette|showPalette]] to include open panes in the invoking window. Add providers for documents, history, or other app data alongside commands.

Assign different IDs to different destinations, even when titles match. Give two providers the same ID when they describe the *same* destination: for example, a draft-text hit and an open-pane hit can both use `"pane:\(page.id)"`. The higher score wins; ties respect provider order rather than response timing.

Providers can return asynchronously. A new query cancels the old query; late results won't overwrite the current list. Keep slow file or network work off the main actor, and have the provider enforce your app’s privacy boundaries. The demo’s [[Examples/BendChrome/App/Demo.swift|workspace search]] combines commands, open panes and matches inside drafts.
