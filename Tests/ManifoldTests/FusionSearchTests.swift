import Manifold
import Testing

@MainActor private final class DelayedProvider {
    var reply: CheckedContinuation<[SearchHit], Never>?
    func wait() async -> [SearchHit] { await withCheckedContinuation { reply = $0 } }
}

@Test @MainActor func fusionRanksDeduplicatesAndRejectsStaleReplies() async throws {
    let search = FusionSearch(), old = DelayedProvider(), late = DelayedProvider()
    let hit: (String, String, Int) -> SearchHit = { id, title, score in
        SearchHit(id: id, title: title, score: score) {}
    }
    search.update("old", providers: [SearchProvider { _ in await old.wait() }])
    while old.reply == nil { await Task.yield() }
    search.update("new", providers: [
        SearchProvider { _ in [hit("same","Low",1), hit("selected","Selected",2)] },
        SearchProvider { _ in await late.wait() }
    ])
    while late.reply == nil || search.results.count != 2 { await Task.yield() }
    search.choose(1)
    late.reply?.resume(returning: [hit("first","First",20), hit("same","Winner",10)])
    old.reply?.resume(returning: [hit("obsolete","Stale",100)])
    while search.pending { await Task.yield() }
    #expect(search.results.map(\.title) == ["First","Winner","Selected"])
    #expect(search.selection == "same")
    search.move(1); #expect(search.selection == "selected")
    search.move(1); #expect(search.selection == "selected")
    search.cancel()
    #expect(search.results.isEmpty && search.selection == nil)
}
