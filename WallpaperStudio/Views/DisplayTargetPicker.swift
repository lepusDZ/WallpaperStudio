import SwiftUI

enum WallpaperDisplayTarget: Hashable {
    case allDisplays
    case display(DisplayID)

    static func soleDisplay(in connected: [DisplayID]) -> Self? {
        guard connected.count == 1, let id = connected.first else { return nil }
        return .display(id)
    }

    func apply(_ wallpaperID: UUID, connected: [DisplayID], presented: [DisplayID], using assign: (UUID, DisplayID) -> Void) {
        if self == .allDisplays && Set(connected) != Set(presented) { return }
        for id in destinations(in: connected) { assign(wallpaperID, id) }
    }

    func destinations(in connected: [DisplayID]) -> [DisplayID] {
        switch self {
        case .allDisplays: return connected
        case .display(let id): return connected.contains(id) ? [id] : []
        }
    }
}

struct DisplayTargetPicker: View {
    let displays: [DisplayDescriptor]
    @Binding var selection: WallpaperDisplayTarget?

    var body: some View {
        Picker("Display", selection: $selection) {
            if selection == nil { Text("Choose Display").tag(nil as WallpaperDisplayTarget?) }
            ForEach(displays) { display in
                Text(display.name).tag(Optional(WallpaperDisplayTarget.display(display.id)))
            }
            Divider()
            Text("All Displays").tag(Optional(WallpaperDisplayTarget.allDisplays))
        }
    }
}
