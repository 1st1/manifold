import Foundation

/// IDs identify actions/destinations across providers. Providers sharing an ID
/// intentionally fuse their rows; presentation titles need not be unique.
public struct SearchHit: Identifiable, Sendable {
    public let id, title, detail, symbol, shortcut: String
    public let score: Int
    public let enabled: Bool
    public let perform: @MainActor @Sendable () -> Void
    public init(id: String, title: String, detail: String = "", symbol: String = "magnifyingglass",
                shortcut: String = "", score: Int = 0, enabled: Bool = true,
                perform: @escaping @MainActor @Sendable () -> Void) {
        self.id = id; self.title = title; self.detail = detail; self.symbol = symbol
        self.score = score; self.shortcut = shortcut; self.enabled = enabled; self.perform = perform
    }
}

public struct SearchProvider: Sendable {
    public let search: @MainActor @Sendable (String) async -> [SearchHit]
    public init(_ search: @escaping @MainActor @Sendable (String) async -> [SearchHit]) { self.search = search }
}

public enum PaletteMatching {
    public static func matches(_ query: String, title: String, detail: String) -> Bool {
        let text = title + " " + detail
        return query.split(whereSeparator: \.isWhitespace).allSatisfy { text.localizedCaseInsensitiveContains(String($0)) }
    }
    public static func next(from index: Int, step: Int, count: Int, enabled: (Int) -> Bool) -> Int {
        guard step == 1 || step == -1 else { return index }
        var i = index + step
        while i >= 0 && i < count { if enabled(i) { return i }; i += step }
        return index
    }
}

@MainActor public final class FusionSearch {
    public private(set) var results: [SearchHit] = []
    public private(set) var selection: String?
    public private(set) var pending = false
    public var changed: (() -> Void)?
    private var tasks: [Task<Void, Never>] = []
    private var revision = UUID()
    private var batches: [Int: [SearchHit]] = [:]
    private var chosen: String?
    public init() {}
    public func cancel() {
        revision = UUID(); tasks.forEach { $0.cancel() }; tasks.removeAll()
        batches = [:]; results = []; chosen = nil; selection = nil; pending = false
    }
    public func update(_ query: String, providers: [SearchProvider]) {
        cancel()
        let generation = revision
        pending = !providers.isEmpty; changed?()
        for (i, provider) in providers.enumerated() {
            tasks.append(Task { [weak self] in
                let hits = await provider.search(query)
                guard !Task.isCancelled, let self, revision == generation else { return }
                batches[i] = hits
                // Ties use declaration order and provider rank, never response timing.
                let ordered = batches.keys.sorted().flatMap { batches[$0] ?? [] }.enumerated().sorted {
                    $0.element.score == $1.element.score ? $0.offset < $1.offset : $0.element.score > $1.element.score
                }
                var seen = Set<String>()
                results = ordered.compactMap { seen.insert($0.element.id).inserted ? $0.element : nil }
                selection = chosen.flatMap { id in results.contains { $0.id == id && $0.enabled } ? id : nil }
                    ?? results.first(where: \.enabled)?.id
                pending = batches.count < providers.count
                changed?()
            })
        }
    }
    public func choose(_ index: Int) {
        guard results.indices.contains(index), results[index].enabled else { return }
        chosen = results[index].id; selection = chosen
    }
    public func move(_ step: Int) {
        let i = results.firstIndex { $0.id == selection } ?? -1
        choose(PaletteMatching.next(from: i, step: step, count: results.count) { results[$0].enabled })
    }
}
