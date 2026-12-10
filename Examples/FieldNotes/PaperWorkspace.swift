import Manifold
import SwiftUI

enum Paper {
    static let sheet = Color(red: 0.99, green: 0.97, blue: 0.91)
    static let cover = Color(red: 0.18, green: 0.24, blue: 0.20)
    static let ochre = Color(red: 0.95, green: 0.76, blue: 0.43)
}

struct PaperWorkspace: View {
    @ObservedObject var desktop: WorkspaceDesktop
    let windowID: UUID

    var body: some View {
        if let window = desktop.windows.first(where: { $0.id == windowID }) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 16) {
                    Text("FIELD SERIES  /  VOL. 01").font(.caption.monospaced())
                    Text("Field Notes").font(.system(size: 29, weight: .bold, design: .serif))
                    Divider().overlay(Paper.ochre)
                    WorkspaceTabs(desktop: desktop, window: window, height: 32, spacing: 4) { tab, selected, handle in
                        HStack {
                            Label(tab.title, systemImage: selected ? "bookmark.fill" : "bookmark")
                                .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).frame(height: 32)
                                .modifier(handle)
                            Button { desktop.close(.tab(tab.id)) } label: {
                                Image(systemName: "xmark").frame(width: 24, height: 24)
                            }.accessibilityLabel("Close \(tab.title)").help("Close entry")
                        }.padding(.horizontal, 8).frame(height: 32)
                        .foregroundStyle(selected ? Paper.cover : Paper.sheet)
                        .background(selected ? Paper.ochre : Paper.cover)
                    }
                    Button("New entry", systemImage: "plus") {
                        desktop.openTab(.init("note", title: "Untitled entry"), in: windowID)
                    }
                }.padding(14).foregroundStyle(Paper.sheet).background(Paper.cover)
                .workspaceSidebarWidth(window, desktop: desktop)
                WorkspaceCanvas(desktop: desktop, window: window, headerHeight: 32) { tab, page in
                    HStack {
                        Text(page.title.uppercased()).font(.caption.monospaced().bold()).lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading).paneDragHandle(page, desktop: desktop)
                        PaneActions(page, tab: tab, desktop: desktop)
                    }.padding(.horizontal, 8).frame(maxHeight: .infinity).background(Paper.ochre)
                    .overlay(alignment: .bottom) { Rectangle().fill(Paper.cover).frame(height: 1) }
                }.padding(PaneGeometry.gap)
            }.buttonStyle(.plain).foregroundStyle(Paper.cover).background(Paper.sheet).preferredColorScheme(.light)
            .workspaceDropIndicator { target in
                switch target {
                case .join:
                    Rectangle().strokeBorder(Paper.ochre, style: StrokeStyle(lineWidth: 2, dash: [5, 3]))
                case .beside:
                    Rectangle().fill(Paper.ochre.opacity(0.22))
                        .overlay(Rectangle().strokeBorder(Paper.cover, lineWidth: 2))
                default: EmptyView()
                }
            }
        }
    }
}
