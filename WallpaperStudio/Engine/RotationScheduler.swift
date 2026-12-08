import Foundation

/// A display gets a fresh interval when its configuration changes or playback resumes.
@MainActor
final class RotationScheduler {
    private struct Slot {
        let rotation: WallpaperRotation
        let task: Task<Void, Never>
    }

    private var slots: [DisplayID: Slot] = [:]
    private let wait: @Sendable (WallpaperRotation.Interval) async throws -> Void
    var advance: ((DisplayID) -> Void)?

    init(wait: @escaping @Sendable (WallpaperRotation.Interval) async throws -> Void = { interval in
        try await Task.sleep(for: .seconds(interval.rawValue * 60), tolerance: .seconds(1))
    }) {
        self.wait = wait
    }

    func restart(_ id: DisplayID) {
        guard let slot = slots.removeValue(forKey: id) else { return }
        slot.task.cancel()
        schedule(slot.rotation, on: id)
    }

    func reconcile(_ active: [DisplayID: WallpaperRotation]) {
        for (id, slot) in slots where active[id] != slot.rotation {
            slot.task.cancel()
            slots.removeValue(forKey: id)
        }
        for (id, rotation) in active where slots[id] == nil {
            schedule(rotation, on: id)
        }
    }

    private func schedule(_ rotation: WallpaperRotation, on id: DisplayID) {
        let task = Task { [weak self, wait] in
            while !Task.isCancelled {
                do { try await wait(rotation.interval) } catch { return }
                guard !Task.isCancelled, let self else { return }
                self.advance?(id)
            }
        }
        slots[id] = Slot(rotation: rotation, task: task)
    }

    isolated deinit { reconcile([:]) }
}
