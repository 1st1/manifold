# Workspace shell

[[Sources/Manifold/WorkspaceWindows.swift#WorkspaceWindows]] presents windows for a [[Sources/Manifold/WorkspaceDesktop.swift#WorkspaceDesktop]]. The desktop owns pane identity and moves; each app supplies its content factory.

[[Sources/Manifold/WorkspaceShell.swift#WorkspaceShell]] presents ordered sidebar tabs, draggable headers, tiled surfaces and resize dividers. Native pane hosts clip the content’s bottom corners. A move reuses the live instance even when its original window closes.

Dropping onto a pane header inserts above it. Just outside a pane, nearby visible edges remain targets across the divider or canvas margin. [[Tests/ManifoldTests/ShellGestureTests.swift#ShellGestureTests#dragDraftHeaderAboveWebForm]] sends mouse events through the source window to verify both placements.

## Spring-loaded tab dragging

[[Sources/Manifold/WorkspaceDragging.swift#Grip]] uses [[Sources/Manifold/SidebarDragPolicy.swift#SidebarDragPolicy]] to distinguish row-center joins, insertion gaps and temporary tab selection. Only mouse-up commits a move.

Hovering a different sidebar row for 400 ms reveals its canvas without releasing the original press. Returning a pane to its source tab reveals it immediately; returning a tab drag waits 500 ms. Leaving a pending target or cancelling invalidates the timer. The source window retains capture across the view replacement. [[Tests/ManifoldTests/ShellGestureTests.swift#ShellGestureTests#hoverActivatesTabWithoutLosingDraggedPaneOrTab]] verifies both kinds of drag through activation, return and edge drop.

A pane dropped on a row lands beside its focused leaf; a whole tab joins as an intact split tree. [[Tests/ManifoldTests/WorkspaceTests.swift#sidebarPaneMergeUsesFocusedLeafAndTabMergeKeepsTree]] distinguishes these cases.

During a sidebar reorder the source label lifts at the original grab point. Neighbors shift by one row stride to show the insertion slot; there is no insertion line. A join instead outlines the destination row. Neither preview changes the saved order.

## Presentation

[[Sources/Manifold/WorkspaceShell.swift#WorkspaceTabs]] pairs stationary hit zones with app-rendered rows. [[Sources/Manifold/WorkspaceShell.swift#WorkspaceCanvas]] owns live mounting, geometry, and dividers while the app renders the header.

[[Examples/BendChrome/BendWorkspace.swift#BendWorkspace]] composes the same primitives with app-owned glass and traffic-light alignment. Native gesture capture belongs to [[Sources/Manifold/WorkspaceDragging.swift#Grip]], independent of those materials.

## Commands and search

[[Sources/Manifold/SearchPalette.swift#SearchPalette]] presents the same keyboard-driven panel for commands and workspace search. Apps supply providers and an invocation-context check.

[[Sources/Manifold/FusionSearch.swift#FusionSearch]] cancels superseded queries, merges ranked batches by stable ID, and retains explicit selection as results arrive. [[Examples/BendChrome/App/Demo.swift]] demonstrates commands, pane navigation, and matching open drafts.
