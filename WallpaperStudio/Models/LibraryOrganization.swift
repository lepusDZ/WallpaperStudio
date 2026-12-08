import Foundation

struct WallpaperCollection: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var name: String
    var members: Set<UUID>
}

struct DisplayProfile: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var name: String
    var assignments: [WallpaperDisplayAssignment]
}

struct SpanMembership: Codable, Hashable, Sendable {
    let id: UUID
    let count: Int
}

enum LibrarySection: Hashable {
    case all, favorites, recent, starters, collection(UUID)
}

struct MediaFacts: Codable, Hashable, Sendable {
    let width: Int
    let height: Int
    let bytes: Int64
}

enum LibraryAspect: String, CaseIterable {
    case any, landscape, portrait, square
    func includes(_ facts: MediaFacts?) -> Bool {
        guard self != .any else { return true }
        guard let facts else { return false }
        switch self {
        case .landscape: return facts.width > facts.height
        case .portrait: return facts.height > facts.width
        case .square: return facts.width == facts.height
        case .any: return true
        }
    }
}

extension WallpaperLibraryState {
    func items(in section: LibrarySection, query: String, type: WallpaperType?, aspect: LibraryAspect,
               minimumLongEdge: Int, sortByName: Bool) -> [Wallpaper] {
        if section == .starters { return [] }
        let members: Set<UUID>?
        if case let .collection(id) = section {
            members = collections.first { $0.id == id }?.members ?? []
        } else { members = nil }
        let recent = Set(recentlyApplied)
        let results = visible(query: query, favoritesOnly: section == .favorites, sortByName: sortByName).filter { item in
            (type == nil || item.type == type) && (members?.contains(item.id) ?? true)
                && aspect.includes(item.mediaFacts)
                && (minimumLongEdge == 0 || max(item.mediaFacts?.width ?? 0, item.mediaFacts?.height ?? 0) >= minimumLongEdge)
                && (section != .recent || recent.contains(item.id))
        }
        guard section == .recent else { return results }
        let byID = Dictionary(results.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return recentlyApplied.compactMap { byID[$0] }
    }
}

enum LibraryActionError: LocalizedError {
    case name, selection, layout, unavailable, stale
    var errorDescription: String? {
        switch self {
        case .name: "Use a unique name between 1 and 80 UTF-8 bytes."
        case .selection: "The selection has changed. Select the wallpapers again."
        case .layout: "Spanning needs at least two separate, non-mirrored displays in a supported arrangement."
        case .unavailable: "A saved wallpaper or display is unavailable. Restore the media or choose another layout."
        case .stale: "The library changed during this operation. Try again."
        }
    }
}

enum SpanGeometry {
    static var enabled: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["WALLPAPER_STUDIO_SPAN"] == "1"
        #else
        false
        #endif
    }

    /// AppKit frames are in post-rotation desktop points, including negative origins.
    static func viewports(_ displays: [DisplayDescriptor]) -> [DisplayID: CGRect]? {
        guard displays.count >= 2, Set(displays.map(\.id)).count == displays.count else { return nil }
        var canvas = CGRect.null
        for (index, display) in displays.enumerated() {
            let frame = display.logicalFrame
            guard !display.mirrored, frame.width > 0, frame.height > 0,
                  [frame.minX, frame.minY, frame.maxX, frame.maxY].allSatisfy({ $0.isFinite }),
                  displays.prefix(index).allSatisfy({ $0.logicalFrame.intersection(frame).isEmpty })
            else { return nil }
            canvas = canvas.union(frame)
        }
        let scale = displays.map(\.backingScaleFactor).max() ?? 1
        guard scale.isFinite, scale > 0, max(canvas.width, canvas.height) * scale <= 16384,
              canvas.width * canvas.height * displays.reduce(CGFloat.zero, { $0 + $1.backingScaleFactor * $1.backingScaleFactor }) <= 80_000_000 else { return nil }
        return Dictionary(uniqueKeysWithValues: displays.map { display in
            (display.id, canvas.offsetBy(dx: -display.logicalFrame.minX, dy: -display.logicalFrame.minY))
        })
    }
}

extension WallpaperLibraryState {
    mutating func forget(_ ids: Set<UUID>) {
        recentlyApplied.removeAll { ids.contains($0) }
        for index in collections.indices { collections[index].members.subtract(ids) }
        for index in displayProfiles.indices {
            displayProfiles[index].assignments.removeAll { ids.contains($0.wallpaperID) }
        }
        previousLayout?.removeAll { ids.contains($0.wallpaperID) }
    }
}

extension WallpaperLibrary {
    private func name(_ text: String, excluding existing: [String]) throws -> String {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...80).contains(cleaned.utf8.count), cleaned.rangeOfCharacter(from: .controlCharacters) == nil,
              !existing.contains(where: { $0.localizedCaseInsensitiveCompare(cleaned) == .orderedSame })
        else { throw LibraryActionError.name }
        return cleaned
    }

    func createCollection(_ text: String, members: Set<UUID>) throws -> UUID {
        let title = try name(text, excluding: state.collections.map(\.name))
        guard members.isSubset(of: Set(wallpapers.map(\.id))) else { throw LibraryActionError.selection }
        let group = WallpaperCollection(id: UUID(), name: title, members: members)
        var next = state
        next.collections.append(group)
        try commit(next)
        return group.id
    }

    func updateCollection(_ original: WallpaperCollection, title: String, members: Set<UUID>) throws {
        guard let index = state.collections.firstIndex(of: original) else { throw LibraryActionError.stale }
        let title = try name(title, excluding: state.collections.filter { $0.id != original.id }.map(\.name))
        guard members.isSubset(of: Set(wallpapers.map(\.id))) else { throw LibraryActionError.selection }
        var next = state
        next.collections[index].name = title
        next.collections[index].members = members
        try commit(next)
    }

    func deleteCollection(_ id: UUID) throws {
        func stopRotations(in assignments: inout [WallpaperDisplayAssignment]) {
            for index in assignments.indices where assignments[index].rotation?.source == .collection(id) {
                assignments[index].rotation = nil
            }
        }
        var next = state
        next.collections.removeAll { $0.id == id }
        stopRotations(in: &next.assignments)
        for index in next.displayProfiles.indices { stopRotations(in: &next.displayProfiles[index].assignments) }
        if var previous = next.previousLayout {
            stopRotations(in: &previous)
            next.previousLayout = previous
        }
        try commit(next)
    }

    enum BatchEdit {
        case favorite(Bool), tag(String), membership(UUID, Bool), move(from: UUID, to: UUID)
    }

    func batchEdit(_ ids: Set<UUID>, edit: BatchEdit) throws {
        guard !ids.isEmpty, ids.isSubset(of: Set(wallpapers.map(\.id))) else { throw LibraryActionError.selection }
        var next = state
        switch edit {
        case let .move(source, destination):
            guard source != destination,
                  let from = next.collections.firstIndex(where: { $0.id == source }),
                  let to = next.collections.firstIndex(where: { $0.id == destination }),
                  ids.isSubset(of: next.collections[from].members) else { throw LibraryActionError.selection }
            next.collections[from].members.subtract(ids)
            next.collections[to].members.formUnion(ids)
        case .membership(let id, let add):
            guard let index = next.collections.firstIndex(where: { $0.id == id }) else { throw LibraryActionError.selection }
            if add { next.collections[index].members.formUnion(ids) } else { next.collections[index].members.subtract(ids) }
        case .favorite, .tag:
            for index in next.wallpapers.indices where ids.contains(next.wallpapers[index].id) {
                switch edit {
                case .favorite(let value): next.wallpapers[index].isFavorite = value
                case .tag(let text): try next.wallpapers[index].addLocalTag(text)
                case .membership, .move: break
                }
                if next.wallpapers[index] != state.wallpapers[index] { next.wallpapers[index].updatedAt = Date() }
            }
        }
        try commit(next)
    }

    func saveProfile(_ text: String, renaming id: UUID? = nil) throws {
        var next = state
        let title = try name(text, excluding: next.displayProfiles.filter { $0.id != id }.map(\.name))
        if let id {
            guard let i = next.displayProfiles.firstIndex(where: { $0.id == id }) else { throw LibraryActionError.selection }
            next.displayProfiles[i].name = title
        } else {
            next.displayProfiles.append(.init(id: UUID(), name: title, assignments: assignments))
        }
        try commit(next)
    }
}
