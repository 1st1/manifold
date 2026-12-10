import SwiftUI

@MainActor func popupBackdrop(_ content: NSView) -> NSView {
    if #available(macOS 26, *), !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
        let glass = NSGlassEffectView()
        glass.cornerRadius = 18; glass.contentView = content
        return glass
    }
    content.wantsLayer = true
    content.layer?.cornerRadius = 18; content.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
    return content
}

struct WorkspaceBackdrop: View {
    @Environment(\.accessibilityReduceTransparency) private var reduced
    let darkening: Double
    var body: some View {
        ZStack {
            if reduced { Color(nsColor: .windowBackgroundColor) }
            else if #available(macOS 26, *) { Color.clear.glassEffect(.regular, in: Rectangle()) }
            else { Rectangle().fill(.regularMaterial) }
            Color.black.opacity(darkening)
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct SelectionGlass: ViewModifier {
    let selected: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduced
    @ViewBuilder func body(content: Content) -> some View {
        if reduced { content.background(.primary.opacity(selected ? 0.17 : 0), in: Capsule()) }
        else if #available(macOS 26, *) { content.glassEffect(selected ? .regular.interactive() : .identity, in: Capsule()) }
        else { content.background { if selected { Capsule().fill(.regularMaterial) } } }
    }
}
