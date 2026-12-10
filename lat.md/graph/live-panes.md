# Live panes

[[Sources/Manifold/LivePane.swift#LivePane]] owns a stable ID and one AppKit view or SwiftUI hosting view. The consumer retains the pane independently of any window or layout.

[[Sources/Manifold/LivePane.swift#LivePaneHost]] mounts one pane at a time. Moving or displacing it detaches its view without closing it. The destination restores its remembered first responder when possible; key-window activation remains a consumer decision.

An explicit close is terminal and invokes the consumer callback once. [[Sources/Manifold/LivePane.swift#PaneMount]] also supports consumers with custom view hierarchies: detachment checks the current parent, so an obsolete host cannot remove a view from its new window.

[[Tests/ManifoldTests/LivePaneTests.swift#moveLiveEditorAndWebFormAcrossWindows]] swaps a SwiftUI draft and a live web document across offscreen windows and checks text, responder identity, cleanup and close behavior. [[Examples/BendChrome/App/Demo.swift]] exercises the same boundary interactively.
