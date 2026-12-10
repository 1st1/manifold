# Tiling

Manifold lays out stable pane IDs without owning their content, windows or application state. Bend consumes this model through SwiftPM.

[[Sources/Manifold/PaneLayout.swift#PaneLayout]] is the persisted binary split tree. Moving a pane removes and reinserts the same leaf; unrelated branches retain their IDs. Split axes, fractions and optional automatic sizing keep the encoding used by existing Bend sessions.

[[Sources/Manifold/PaneGeometry.swift#PaneGeometry]] resolves leaves and dividers into frames, taking automatic proportions and minimum dimensions into account. [[Sources/Manifold/PaneDropEdge.swift#PaneDropEdge]] normalizes pointer position for destination-edge previews.

[[Tests/ManifoldTests/LayoutTests.swift#legacyLayoutRemainsReadableAfterExtraction]] decodes a saved split without automatic-sizing metadata, verifies its manual proportions and moves a leaf without changing its ID.
