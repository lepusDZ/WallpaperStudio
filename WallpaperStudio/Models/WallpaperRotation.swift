import Foundation

struct WallpaperRotation: Hashable, Codable, Sendable {
    enum Source: Hashable, Codable, Sendable {
        case library, favorites, collection(UUID)
    }

    enum Interval: Int, CaseIterable, Codable, Sendable {
        case minute = 1, fiveMinutes = 5, quarterHour = 15, hour = 60, day = 1440
    }

    var source: Source = .library
    var interval: Interval = .quarterHour
    var shuffle = false

    func candidates(in state: WallpaperLibraryState, excluding missing: Set<UUID>) -> [UUID] {
        let section: LibrarySection
        switch source {
        case .library: section = .all
        case .favorites: section = .favorites
        case .collection(let id): section = .collection(id)
        }
        return state.items(in: section, query: "", type: nil, aspect: .any,
                           minimumLongEdge: 0, sortByName: true)
            .map(\.id).filter { !missing.contains($0) }
    }
}

struct RotationCursor {
    private var played = Set<UUID>()

    mutating func next(among candidates: [UUID], after current: UUID?, shuffle: Bool) -> UUID? {
        guard !candidates.isEmpty else { return nil }
        if !shuffle {
            guard let current, let index = candidates.firstIndex(of: current) else { return candidates.first }
            return candidates[(index + 1) % candidates.count]
        }

        played.formIntersection(candidates)
        if let current, candidates.contains(current) { played.insert(current) }
        var remaining = candidates.filter { !played.contains($0) }
        if remaining.isEmpty {
            played.removeAll()
            remaining = candidates.count > 1 ? candidates.filter { $0 != current } : candidates
        }
        let choice = remaining.randomElement()
        if let choice { played.insert(choice) }
        return choice
    }
}
