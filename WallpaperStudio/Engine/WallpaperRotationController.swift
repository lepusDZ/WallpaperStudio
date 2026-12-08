import Combine
import Foundation

enum RotationError: LocalizedError {
    case empty, inactive, paused, span
    var errorDescription: String? {
        switch self {
        case .empty: "This playlist has no available wallpapers. Choose another source or add media."
        case .inactive: "Start a rotation on this display first."
        case .paused: "Rotation will resume when playback is available."
        case .span: "Set an individual wallpaper on this display before starting a rotation."
        }
    }
}

@MainActor
final class WallpaperRotationController: ObservableObject {
    private let engine: WallpaperEngine
    private let library: WallpaperLibrary
    private let scheduler = RotationScheduler()
    private var observation: AnyCancellable?
    private var cursors: [DisplayID: RotationCursor] = [:]
    private var lastFailed: [DisplayID: UUID] = [:]
    private var configured: [DisplayID: WallpaperRotation] = [:]
    @Published private(set) var issues: [DisplayID: String] = [:]
    @Published private(set) var nextChange: [DisplayID: Date] = [:]

    init(engine: WallpaperEngine, library: WallpaperLibrary) {
        self.engine = engine
        self.library = library
    }

    func start() {
        scheduler.advance = { [weak self] id in
            guard let self else { return }
            do { try self.advance(id, manual: false) }
            catch { self.issues[id] = error.localizedDescription }
            if let rotation = self.configured[id] { self.setDeadline(for: id, rotation: rotation) }
        }
        engine.onPolicyChange = { [weak self] in self?.refresh() }
        observation = library.$state.map(\.assignments).removeDuplicates().sink { [weak self] assignments in
            self?.refresh(assignments)
        }
    }

    func stop() {
        observation?.cancel()
        engine.onPolicyChange = nil
        scheduler.reconcile([:])
        nextChange.removeAll()
    }

    func refresh(_ assignments: [WallpaperDisplayAssignment]? = nil) {
        let connected = Set(engine.displays.map(\.id))
        var desired: [DisplayID: WallpaperRotation] = [:]
        let assignments = assignments ?? library.assignments
        let restored = DisplayReconnectMatcher.match(assignments: assignments, currentDisplays: engine.displays)
        let matched = Set(restored.filter { $0.display.id.rawValue == $0.assignment.displayIdentity.persistentID }
            .map(\.display.id))
        for assignment in assignments {
            let id = DisplayID(rawValue: assignment.displayIdentity.persistentID)
            // A recycled Core Graphics number alone cannot authorize a rotation on another monitor.
            let liveSelection = engine.wallpaperAssignments[id]?.id == assignment.wallpaperID
            if connected.contains(id), assignment.span == nil, matched.contains(id) || liveSelection {
                desired[id] = assignment.rotation
            }
        }
        for id in Set(configured.keys).union(desired.keys) where configured[id] != desired[id] {
            cursors[id] = nil
            lastFailed[id] = nil
            issues[id] = nil
            nextChange[id] = nil
        }
        configured = desired
        let active = desired.filter { eligible($0.key) }
        for id in nextChange.keys where active[id] == nil { nextChange[id] = nil }
        for (id, rotation) in active where nextChange[id] == nil { setDeadline(for: id, rotation: rotation) }
        scheduler.reconcile(active)
    }

    private func eligible(_ id: DisplayID) -> Bool {
        engine.policy(for: id, enabled: engine.state != .paused) != .paused
    }

    private func setDeadline(for id: DisplayID, rotation: WallpaperRotation) {
        nextChange[id] = Date().addingTimeInterval(TimeInterval(rotation.interval.rawValue * 60))
    }

    func configure(_ rotation: WallpaperRotation?, on id: DisplayID) throws {
        guard let display = engine.displays.first(where: { $0.id == id }) else { throw WallpaperLibraryError.displayNotFound }
        let previous = library.assignments.first { $0.displayIdentity.persistentID == id.rawValue }
        if let rotation {
            guard previous?.span == nil else { throw RotationError.span }
            let candidates = rotation.candidates(in: library.state, excluding: library.missingAssetIDs)
            guard let first = candidates.first else { throw RotationError.empty }
            let selected = previous.map(\.wallpaperID).flatMap { candidates.contains($0) ? $0 : nil } ?? first
            try install(selected, rotation: rotation, previous: previous, display: display)
        } else {
            var next = library.state
            guard let index = next.assignments.firstIndex(where: { $0.displayIdentity.persistentID == id.rawValue })
            else { return }
            next.assignments[index].rotation = nil
            try library.commit(next)
        }
    }

    func advance(_ id: DisplayID, manual: Bool = true) throws {
        guard let display = engine.displays.first(where: { $0.id == id }) else { throw WallpaperLibraryError.displayNotFound }
        guard let previous = library.assignments.first(where: { $0.displayIdentity.persistentID == id.rawValue }),
              let rotation = previous.rotation else { throw RotationError.inactive }
        guard configured[id] == rotation, eligible(id) else { throw RotationError.paused }
        var cursor = cursors[id] ?? RotationCursor()
        let candidates = rotation.candidates(in: library.state, excluding: library.missingAssetIDs)
        guard let wallpaperID = cursor.next(among: candidates, after: lastFailed[id] ?? previous.wallpaperID, shuffle: rotation.shuffle)
        else { throw RotationError.empty }
        do {
            try install(wallpaperID, rotation: rotation, previous: previous, display: display)
        } catch {
            lastFailed[id] = wallpaperID
            cursors[id] = cursor
            throw error
        }
        lastFailed[id] = nil
        cursors[id] = cursor
        if manual {
            scheduler.restart(id)
            setDeadline(for: id, rotation: rotation)
        }
        issues[id] = nil
    }

    private func install(_ id: UUID, rotation: WallpaperRotation, previous: WallpaperDisplayAssignment?,
                         display: DisplayDescriptor) throws {
        guard let item = library.wallpaper(withID: id) else { throw WallpaperLibraryError.wallpaperNotFound }
        var assignment = WallpaperDisplayAssignment(displayIdentity: .init(display: display), wallpaperID: id)
        if let previous, previous.wallpaperID == id { assignment = previous }
        assignment.rotation = rotation
        var next = library.state
        if let index = next.assignments.firstIndex(where: { $0.displayIdentity.persistentID == display.id.rawValue }) {
            next.assignments[index] = assignment
        } else {
            next.assignments.append(assignment)
        }
        if previous?.wallpaperID == id, engine.hasSession(for: display.id, wallpaperID: id) {
            try library.commit(next)
        } else {
            try engine.install(item, assignment: assignment, on: display) { try library.commit(next) }
            refresh()
        }
    }
}
