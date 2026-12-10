# Workspace API guide

Choose the highest layer that lets your app own the UI it needs. Window presentation, workspace state, split geometry, and live content are separate: adopting one does not require adopting them all.

## Choose a starting point

The key decision is who draws the pane header. Owning the native window is a separate choice.

| What your app needs | Start with | What your app owns |
| --- | --- | --- |
| Native window lifecycle, including tear-off | [[Sources/Manifold/WorkspaceWindows.swift#WorkspaceWindows]] | The window content builder, native window configuration, and saving the workspace. Retain the presenter; it creates and retires native windows as the desktop changes. |
| The standard sidebar and pane headers in an existing window | [[Sources/Manifold/WorkspaceShell.swift#WorkspaceShell]] | Window creation and lifecycle. Supply the shared desktop and the ID of the window to render. |
| Custom pane headers, buttons, or a different sidebar | [[Sources/Manifold/WorkspaceShell.swift#WorkspaceTabs]] and [[Sources/Manifold/WorkspaceShell.swift#WorkspaceCanvas]] | Supply SwiftUI row and header views. The primitives own hit testing, drag capture, resizing, live hosts, and transfer. |
| An existing app-specific tab or session model | [[Sources/Manifold/Workspace.swift#TiledTab]] and [[Sources/Manifold/Workspace.swift#TiledWindowModel]] | Your model and UI. Adopt the protocols for shared tab operations, or use just geometry and native view mounting. |

## How the layers interact

Follow the arrows from either UI to see what it delegates. The model keeps a description of each pane; the factory supplies the live object. Changing where a pane appears does not mean asking the factory to recreate it.

```mermaid
flowchart TD
    Windows[WorkspaceWindows] -->|content builder| UI[App-owned view or neutral shell]
    UI -->|row builder| Tabs[WorkspaceTabs]
    UI -->|header builder| Canvas[WorkspaceCanvas]
    Tabs -->|capture and drop| Desktop[WorkspaceDesktop]
    Canvas -->|focus and transfer| Desktop
    Desktop -->|selected tab and layout| Geometry[PaneGeometry]
    Geometry -->|frames and dividers| Canvas
    Desktop -->|first content request| Factory[App pane factory]
    Factory -->|returns| Pane[LivePane]
    Canvas -->|places| Host[LivePaneHost]
    Host -->|mounts| Pane
```

For example, when a header drag ends, the standard shell sends a source and destination to [[Sources/Manifold/WorkspaceDesktop.swift#WorkspaceDesktop#drop]]. The desktop updates the window models. The presenter reconciles windows, and each shell uses [[Sources/Manifold/PaneGeometry.swift#PaneGeometry]] to place hosts in the new layout. [[Sources/Manifold/LivePane.swift#LivePaneHost]] mounts the same live pane at its destination.

## Compose a pane header

Supply a header closure to [[Sources/Manifold/WorkspaceShell.swift#WorkspaceCanvas]]. Its siblings can be ordinary SwiftUI controls, including editable fields. Only the region marked as the drag handle captures the pointer.

```swift
WorkspaceCanvas(desktop: desktop, window: window) { tab, page in
    HStack {
        Image(systemName: "line.3.horizontal").frame(width: 24, height: 24)
            .paneDragHandle(page, desktop: desktop)
        TextField("Title", text: titleBinding(for: page.id))
        Button("Save") { save(page.id) }
        PaneActions(page, tab: tab, desktop: desktop)
    }
}
```

Here the app supplies its title binding and save action. [[Sources/Manifold/WorkspaceShell.swift#PaneActions]] provides close, maximize, restore, and the focused-pane keyboard shortcut. A drag handle transfers the live pane without closing it.

## Draw drop indicators

Apply `workspaceDropIndicator` to the destination sidebar, canvas, or a common ancestor. The builder draws inside the resolved drop bounds; Manifold owns hit testing, hover activation, and the eventual transfer.

The builder receives a [[Sources/Manifold/WorkspaceDesktop.swift#WorkspaceDrop]]: `.join(tabID)` for a row-center join, or `.beside(paneID, edge)` for a pane split. Reordering between rows still opens a gap. [[Examples/FieldNotes/PaperWorkspace.swift#PaperWorkspace]] uses square ink and ochre indicators for both destinations.

## Compose a sidebar and window

Observe the desktop in your root view and look up the current window by ID. Give that window to the tab list and canvas on each update so selection and transfers are reflected in both views.

[[Sources/Manifold/WorkspaceShell.swift#WorkspaceTabs]] takes a row builder, row height, and spacing. The same builder supplies the lifted row. Apply `workspaceSidebarWidth(window, desktop: desktop)` to the containing sidebar for the edge handle and persisted width. Put workspace commands or search buttons alongside the list.

For a simple tab, the two-argument row builder makes the whole row selectable and draggable. For an interactive row, accept a third argument, [[Sources/Manifold/WorkspaceShell.swift#TabDragHandle]], and apply `.modifier(handle)` only to the label or grip. Put the rename field, mute button, or other controls beside it. The whole row still receives drops.

For a top or bottom strip, pass `axis: .horizontal` and optionally `tabWidth:`. Scrolling, reorder gaps, and drop targeting follow the strip’s axis. For a right sidebar, place the vertical list after the canvas and pass `edge: .trailing` to the width modifier. In the glass example, use **⌘⇧P → Place Tabs: Top** (or Left, Right, Bottom) to switch these layouts without replacing the desktop or saving tab placement into the pane tree.

[[Examples/BendChrome/BendWorkspace.swift#BendWorkspace]] is the working glass composition. It configures the native window and supplies titlebars, actions, and sidebar rows; [[Examples/BendChrome/Glass.swift]] contains its materials and accessibility fallback. Run `swift run manifold-demo --preview` to try it with a fresh layout.

For tabs in a full-size native titlebar, the example disables automatic window movement before showing the window. It applies `workspaceWindowDragHandle()` to a separate grip beside the traffic lights. It also applies `workspaceWindowDragHandle(excludingTabRows: true)` to the top strip: dragging unused space moves the window, while a press on a visible row belongs to the tab through mouse-up.

For an opaque alternative, run `swift run field-notes`. Compare [[Examples/FieldNotes/PaperWorkspace.swift#PaperWorkspace]] with the glass example: the sidebar rows, colors, and headers change, but both use the same tab drag, pane actions, and resize behavior. Field Notes opens two editable entries in a split and a second tab for trying transfers; edits last for the session.
