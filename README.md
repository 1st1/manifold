# Manifold

A Swift package for building tiled macOS apps, including a content-independent layout engine and live pane hosts for AppKit and SwiftUI.

[App-author guide](lat.md/lat.md) · [First workspace](lat.md/getting-started.md) · [Internal architecture and tests](lat.md/graph/graph.md)

`import Manifold` to build a `PaneLayout`, split or move its UUID-addressed leaves, and resolve their frames and divider constraints with `PaneGeometry`. The library has no WebKit, terminal, or Bend dependency. Run `swift test` here.

Run `swift run manifold-demo` for **Manifold Studio**, a standalone workspace with a SwiftUI notebook and a live web form. Drag a pane header to a pane edge, sidebar tab or the desktop. Use **⌘⇧P** for commands and **⌘K** for commands, open panes and draft text. Use **Workspace → Tab Placement** or search for **Place Tabs** in the command palette. Top tabs share the traffic-light row. Layout descriptors restore on relaunch; draft and form contents are live session state.

### Compose your own chrome

Run `swift run field-notes` for an opaque, paper-and-ink alternative to the glass demo. The [Field Notes composition](Examples/FieldNotes/PaperWorkspace.swift) uses the same tab and pane primitives with a forest-green index, ochre labels, and editable pages. Notes last for the session.

`WorkspaceTabs` takes your row view; `WorkspaceCanvas` takes your pane header. Put `paneDragHandle` on the draggable part of the header and place fields or buttons beside it. `PaneActions` supplies maximize, restore and close. The framework handles resizing, spring-loaded tabs, and cross-window transfers.

For the Bend look, copy the [working composition](Examples/BendChrome/BendWorkspace.swift) and [glass helpers](Examples/BendChrome/Glass.swift). Pass your view to `WorkspaceWindows(desktop:configure:content:)`, or host it in your own window. Without a content builder the presenter uses a minimal unstyled shell.

Apps can use the model, `LivePane`, search providers and drag policies independently of this shell. Closing a live pane invokes its consumer callback; moving it does not. The optional `Examples/GhosttyWorkspace` package shows a shell, browser and editor in one workspace without adding a terminal dependency to Manifold.

During development keep the Manifold and Bend checkouts in sibling directories. Bend's `manifold/tiling-core` worktree references `../manifold` directly. See [the migration plan](PLAN.md) for milestones and acceptance criteria.
