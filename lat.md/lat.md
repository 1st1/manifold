# Manifold

Manifold is a Swift package for building tiled macOS apps. Give it a factory for your content; it supplies windows, sidebar tabs, movable panes, a command palette, and search.

Start with [[getting-started|Your first workspace]]. For a running example, execute `swift run manifold-demo` from the repository root. Type in the notebook, drag its header to a different tab, and try finding the draft with **⌘K**.

## App-author guides

Choose a guide by what you're building:

- [[getting-started|Your first workspace]] — add the package, open a window and split it between SwiftUI and AppKit content.
- [[api|Workspace API guide]] — choose a layer, see how the APIs interact, and find the customization boundary for pane titlebars.
- [[working-with-panes|Working with panes]] — decide what survives a move, a close or an app restart.
- [[commands-and-search|Commands and workspace search]] — connect app actions and searchable data to one keyboard-driven panel.

## Inside Manifold

Use the internal graph when changing the framework or tracing a regression.

- [[graph|The internal graph]] — architecture, implementation decisions, and test coverage.
