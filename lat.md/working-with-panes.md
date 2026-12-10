# Working with panes

A tab is a layout of panes. A pane has two parts: a description you can save, and a live view that can move. Keep that distinction when embedding an editor, browser, or long-running terminal.

## Move, detach, and close

Moving a pane transfers its live instance. Dropping it on the desktop opens a new window; dropping it on a tab row places it next to the focused pane. Dragging a whole tab preserves its split tree.

Hold a dragged header over a sidebar tab to reveal that tab’s panes, then release on the edge where you want the content. Release between sidebar rows to insert a tab instead. Escape cancels before the transfer is committed.

To detach a whole tab, drag its sidebar row outside the window. A floating preview shows the tab’s split layout. Release over the desktop to open that layout in a new window with the same live panes.

Keep the business decision about *closing* in your app. A local terminal might stop its shell; a remote terminal might just disconnect its client. Pass that behavior as the `onClose` closure when creating a [[Sources/Manifold/LivePane.swift#LivePane|live pane]]. Rearranging it does not invoke the closure. See the [[Examples/GhosttyWorkspace|optional Ghostty example]] for a real shell.

## Adjust the workspace

Drag the sidebar’s right edge to resize it between 200 and 400 points. Each window remembers its own width.

In a split tab, click the diagonal arrows in a pane header to maximize that pane. Click again to restore the original split, or press **⌘⇧Return** to toggle the focused pane. Other panes stay alive. Each tab remembers its maximized pane when you switch tabs or save the workspace.

## Restore a workspace


Save the result of [[Sources/Manifold/WorkspaceDesktop.swift#WorkspaceDesktop#snapshot|snapshot()]] when your app saves its layout. Decode it on the next launch and supply the windows to a new desktop. The factory recreates pane content from each descriptor.

```swift
// Saving: archiveURL is an app-owned location with an existing parent directory.
try desktop.snapshot().write(to: archiveURL, options: .atomic)

// Restoring: makePane is the same factory used for new panes.
let saved = try WorkspaceDesktop.decode(Data(contentsOf: archiveURL))
let restored = WorkspaceDesktop(windows: saved, factory: makePane)
let presenter = WorkspaceWindows(desktop: restored)
```

This restores pane IDs, kinds, titles, payloads, layout and selection. It does not serialize an `NSView`, an unsaved text buffer or a running process. For a document editor, save edits in your document store and put the document key in the descriptor’s `payload`. For a remote shell, save the attachment identifier rather than the process.
