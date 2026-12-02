import Foundation

struct RestoredDisplayAssignment: Equatable {
    let assignment: WallpaperDisplayAssignment
    let display: DisplayDescriptor
}

enum DisplayReconnectMatcher {

    static func match(
        assignments: [WallpaperDisplayAssignment],
        currentDisplays: [DisplayDescriptor]
    ) -> [RestoredDisplayAssignment] {
        // A fallback ID includes a transient CG display number. Route it through
        // hardware matching even when its string happens to be identical.
        let exact = currentDisplays.compactMap { display -> RestoredDisplayAssignment? in
            guard !display.id.rawValue.hasPrefix("fallback-"),
                  let assignment = assignments.first(where: {
                      $0.displayIdentity.persistentID == display.id.rawValue
                  }) else { return nil }
            return RestoredDisplayAssignment(assignment: assignment, display: display)
        }
        let reserved = Set(exact.map { $0.display.id })
        let pending = assignments.filter { assignment in
            !reserved.contains(DisplayID(rawValue: assignment.displayIdentity.persistentID))
        }
        let fallback = pending.compactMap { assignment -> RestoredDisplayAssignment? in
            let candidates = currentDisplays.filter { isHardwareMatch(assignment.displayIdentity, display: $0) }
            guard candidates.count == 1, let display = candidates.first, !reserved.contains(display.id),
                  pending.filter({ isHardwareMatch($0.displayIdentity, display: display) }).count == 1
            else { return nil }
            return RestoredDisplayAssignment(assignment: assignment, display: display)
        }
        return exact + fallback
    }

    private static func isHardwareMatch(
        _ identity: DisplayIdentity,
        display: DisplayDescriptor
    ) -> Bool {
        guard identity.vendorID != 0,
              identity.modelID != 0,
              identity.vendorID == display.vendorID,
              identity.modelID == display.modelID
        else {
            return false
        }

        if identity.serialNumber != 0 {
            return identity.serialNumber
                == display.serialNumber
        }

        return identity.isBuiltIn && display.isBuiltIn
            && !identity.name.isEmpty
            && identity.name == display.name
    }
}
