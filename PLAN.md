# Manifold extraction plan

Use current Bend `main` as the reference application (initial baseline `ba0773b`). Land small, behavior-preserving slices. The parked `experiment/ghostty-terminal` branch is a reference for the second consumer, not the migration base.

| Step | Deliverable | Acceptance check |
| --- | --- | --- |
| 1. Tiling core | SwiftPM library owning the split tree, identity, edge targeting and geometry. Bend consumes the package through narrow compatibility aliases. | Decode a pre-extraction layout; verify sizing, movement and restoration. Compile Bend and run its layout tests against the external implementation. |
| 2. Live pane host | A pane ID owns a long-lived content instance; a host can mount, unmount, move, focus, and explicitly close it. Provide AppKit and SwiftUI adapters. | A tiny second executable imports only Manifold, not BrowseCore. Reparent an unsaved SwiftUI editor and a web form without resetting either or invoking close. |
| 3. Workspace shell | Windows, selected tabs, sidebar rows, focused pane, and serializable per-app pane descriptors. Move Bend onto the shell one window at a time. | Both apps support multiple windows, tab switching and layout restoration. Preserve existing Bend sessions; leave history, profiles, extensions, favorites and private-page policy in Bend. |
| 4. Drag and drop | Extract native gesture ownership, previews, split targeting, sidebar reorder/merge, and cross-window transfer. Consumers provide preview content. | Drag a terminal, a web pane and an editor across windows with live state intact. Cancel a drag without changing ownership; close the emptied source only after a successful move. |
| 5. Command palette | Extract the searchable panel, keyboard navigation, disabled rows and contextual actions. Keep menu validation and shortcut bindings injectable. | Both apps present ⌘⇧P; Escape restores focus and Return executes once in the original context. |
| 6. Fusion search | Add async providers with stable result IDs, cancellation, ranking and deduplication. Use Bend's existing address completion and history scoring as a browser provider. | Search app commands, open panes and app data together. Discard stale results without moving keyboard selection. Bend keeps URL classification, private history behavior and address matching corpus results. |
| 7. Adoption and packaging | Retire temporary aliases where appropriate, document public APIs, and pin a published Manifold version in Bend for CI and release builds. | Build both apps from clean checkouts, run the full Bend suite, and remove the sibling-path/VM staging requirement. |

**First decision gate:** after step 2, review the pane lifecycle against a live terminal from the experiment. A move, an unmount, an explicit close and process exit are different events. Manifold should not decide whether a close ends a Rex session or detaches from it.

**Working estimate:** 3–5 engineering days for the two-consumer proof, 4–7 weeks total for a production-quality migration. Re-estimate after the live cross-window transfer test. Keep the API internal until both apps exercise it.
