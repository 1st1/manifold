import Foundation
import Manifold
import Testing

@Test func legacyLayoutRemainsReadableAfterExtraction() throws {
    // A saved Bend split from before the optional isAutomatic property existed.
    let data = Data("""
    {"split":{"id":"00000000-0000-0000-0000-000000000001","axis":"horizontal","fraction":0.4,
    "first":{"pane":{"_0":"00000000-0000-0000-0000-000000000002"}},
    "second":{"pane":{"_0":"00000000-0000-0000-0000-000000000003"}}}}
    """.utf8)
    let layout = try JSONDecoder().decode(PaneLayout.self, from: data)
    #expect(!layout.usesAutomaticSizing)
    let frames = PaneGeometry(layout: layout, viewport: CGSize(width: 1006, height: 500)).panes
    #expect(frames.map(\.frame.width) == [400, 600])
    let moved = try #require(layout.moving(frames[1].id, beside: frames[0].id, edge: .top))
    #expect(moved.paneIDs == [frames[1].id, frames[0].id])
    #expect(try JSONDecoder().decode(PaneLayout.self, from: JSONEncoder().encode(moved)) == moved)
}
