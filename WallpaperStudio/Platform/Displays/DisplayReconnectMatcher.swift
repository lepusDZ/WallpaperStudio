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
        var availableDisplays = currentDisplays
        var matches: [RestoredDisplayAssignment] = []

        for assignment in assignments {
            guard let index =
                bestMatchIndex(
                    for: assignment.displayIdentity,
                    in: availableDisplays
                )
            else {
                continue
            }

            let display =
                availableDisplays.remove(
                    at: index
                )

            matches.append(
                RestoredDisplayAssignment(
                    assignment: assignment,
                    display: display
                )
            )
        }

        return matches
    }

    static func matches(
        _ identity: DisplayIdentity,
        display: DisplayDescriptor
    ) -> Bool {
        if identity.persistentID
            == display.id.rawValue {
            return true
        }

        return isHardwareMatch(
            identity,
            display: display
        )
    }

    private static func bestMatchIndex(
        for identity: DisplayIdentity,
        in displays: [DisplayDescriptor]
    ) -> Int? {
        if let exactIndex =
            displays.firstIndex(
                where: {
                    $0.id.rawValue
                        == identity.persistentID
                }
            ) {

            return exactIndex
        }

        let hardwareMatches =
            displays.indices.filter {
                isHardwareMatch(
                    identity,
                    display: displays[$0]
                )
            }

        guard hardwareMatches.count == 1 else {
            return nil
        }

        return hardwareMatches[0]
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

        return identity.isBuiltIn
            == display.isBuiltIn
            && !identity.name.isEmpty
            && identity.name == display.name
    }
}
