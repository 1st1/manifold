import Foundation

public enum SplitAxis: String, Codable, Sendable { case horizontal, vertical }

public indirect enum PaneLayout: Codable, Equatable, Sendable {
    case pane(UUID)
    case split(id: UUID, axis: SplitAxis, fraction: Double, first: PaneLayout, second: PaneLayout, isAutomatic: Bool? = nil)

    public var paneIDs: [UUID] {
        switch self {
        case .pane(let id): [id]
        case .split(_, _, _, let first, let second, _): first.paneIDs + second.paneIDs
        }
    }

    public func remappingPanes(_ ids: [UUID: UUID]) -> Self? {
        switch self {
        case .pane(let id): return ids[id].map(Self.pane)
        case .split(_, let axis, let fraction, let first, let second, let automatic):
            guard let a = first.remappingPanes(ids), let b = second.remappingPanes(ids) else { return nil }
            return .split(id: UUID(), axis: axis, fraction: fraction, first: a, second: b, isAutomatic: automatic)
        }
    }

    public func splitting(_ target: UUID, with newID: UUID, axis: SplitAxis) -> Self {
        switch self {
        case .pane(let id):
            return id == target ? .split(id: UUID(), axis: axis, fraction: 0.5, first: self, second: .pane(newID)) : self
        case .split(let id, let direction, let fraction, let first, let second, let automatic):
            return .split(id: id, axis: direction, fraction: fraction,
                          first: first.splitting(target, with: newID, axis: axis),
                          second: second.splitting(target, with: newID, axis: axis), isAutomatic: automatic)
        }
    }

    public func removing(_ target: UUID) -> Self? {
        switch self {
        case .pane(let id): return id == target ? nil : self
        case .split(let id, let axis, let fraction, let first, let second, let automatic):
            let a = first.removing(target), b = second.removing(target)
            if let a, let b { return .split(id: id, axis: axis, fraction: fraction, first: a, second: b, isAutomatic: automatic) }
            return a ?? b
        }
    }

    public func moving(_ source: UUID, beside target: UUID, edge: PaneDropEdge) -> Self? {
        guard source != target, paneIDs.contains(source), paneIDs.contains(target),
              let remaining = removing(source) else { return nil }
        return remaining.inserting(source, beside: target, edge: edge)
    }

    public func inserting(_ source: UUID, beside target: UUID, edge: PaneDropEdge) -> Self? {
        guard !paneIDs.contains(source), paneIDs.contains(target) else { return nil }
        return replacingNode(target) { current in
            .split(id: UUID(), axis: edge.axis, fraction: 0.5,
                   first: edge.isBefore ? .pane(source) : current,
                   second: edge.isBefore ? current : .pane(source))
        }
    }

    public func inserting(_ source: Self, beside target: UUID, edge: PaneDropEdge) -> Self? {
        guard paneIDs.contains(target), Set(paneIDs).isDisjoint(with: source.paneIDs) else { return nil }
        return replacingNode(target) { current in
            .split(id: UUID(), axis: edge.axis, fraction: 0.5,
                   first: edge.isBefore ? source : current,
                   second: edge.isBefore ? current : source)
        }
    }

    public var usesAutomaticSizing: Bool {
        guard case .split(_, _, let fraction, _, _, let automatic) = self else { return false }
        // Older sessions did not record resize intent. Preserve unequal ratios.
        return automatic ?? (fraction == 0.5)
    }

    public func automaticUnits(along axis: SplitAxis) -> Int {
        guard case .split(_, let direction, _, let first, let second, _) = self,
              direction == axis, usesAutomaticSizing else { return 1 }
        return first.automaticUnits(along: axis) + second.automaticUnits(along: axis)
    }

    public func resizing(_ target: UUID, to value: Double, geometry: PaneGeometry? = nil) -> Self {
        guard value.isFinite, nodeIDs.contains(target), !paneIDs.contains(target) else { return self }
        let fractions = Dictionary(uniqueKeysWithValues: (geometry?.dividers ?? []).map {
            ($0.id, Double($0.firstLength / $0.available))
        })
        return fixingSizes(target, to: value, fractions: fractions)
    }

    private func fixingSizes(_ target: UUID, to value: Double, fractions: [UUID: Double]) -> Self {
        switch self {
        case .pane: return self
        case .split(let id, let axis, let fraction, let first, let second, _):
            let units = first.automaticUnits(along: axis)
            let automaticFraction = Double(units) / Double(units + second.automaticUnits(along: axis))
            let retained = usesAutomaticSizing ? (fractions[id] ?? automaticFraction) : fraction
            return .split(id: id, axis: axis, fraction: id == target ? min(0.85, max(0.15, value)) : retained,
                          first: first.fixingSizes(target, to: value, fractions: fractions),
                          second: second.fixingSizes(target, to: value, fractions: fractions), isAutomatic: false)
        }
    }

    // Restore beside the nearest surviving sibling, preserving subsequent edits
    // to the live layout instead of replacing the entire tree with a snapshot.
    public func restoring(_ target: UUID, from previous: Self) -> Self? {
        guard !paneIDs.contains(target) else { return nil }
        if previous.removing(target) == self { return previous }
        guard case .split(_, let axis, let fraction, let first, let second, let automatic) = previous else { return nil }
        let wasFirst = first.paneIDs.contains(target)
        guard wasFirst || second.paneIDs.contains(target) else { return nil }
        if let nested = restoring(target, from: wasFirst ? first : second) { return nested }
        let sibling = wasFirst ? second : first
        for anchor in sibling.nodeIDs {
            if let restored = replacingNode(anchor, transform: { current in
                .split(id: UUID(), axis: axis, fraction: fraction,
                    first: wasFirst ? .pane(target) : current,
                    second: wasFirst ? current : .pane(target), isAutomatic: automatic)
            }) { return restored }
        }
        return nil
    }

    private var nodeIDs: [UUID] {
        switch self {
        case .pane(let id): [id]
        case .split(let id, _, _, let first, let second, _): [id] + first.nodeIDs + second.nodeIDs
        }
    }

    private func replacingNode(_ target: UUID, transform: (Self) -> Self) -> Self? {
        switch self {
        case .pane(let id): return id == target ? transform(self) : nil
        case .split(let id, let axis, let fraction, let first, let second, let automatic):
            if id == target { return transform(self) }
            if let next = first.replacingNode(target, transform: transform) {
                return .split(id: id, axis: axis, fraction: fraction, first: next, second: second, isAutomatic: automatic)
            }
            if let next = second.replacingNode(target, transform: transform) {
                return .split(id: id, axis: axis, fraction: fraction, first: first, second: next, isAutomatic: automatic)
            }
            return nil
        }
    }
}
