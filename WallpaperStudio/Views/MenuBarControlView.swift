import AppKit
import SwiftUI

struct MenuBarControlView: View {
    @ObservedObject var engine: WallpaperEngine
    @ObservedObject var library: WallpaperLibrary
    @ObservedObject var rotation: WallpaperRotationController
    @State private var rotationError: String?
    let onClone: (UUID) -> Void
    let onApply: (UUID, DisplayID) -> Void
    let onClearWallpaper: (DisplayID) -> Void
    let thumbnailURL: (Wallpaper) -> URL?

    @Environment(\.openWindow) private var openWindow
    @State private var target: WallpaperDisplayTarget?

    @State private var lastConnected: Set<DisplayID>?

    private var connected: [DisplayID] { engine.displays.map(\.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Wallpaper Studio", systemImage: "photo.on.rectangle").font(.headline)
            Divider()
            if engine.displays.isEmpty {
                Label("No Connected Displays", systemImage: "display")
            } else {
                if engine.displays.count > 1 {
                    DisplayTargetPicker(displays: engine.displays, selection: $target)
                } else if let display = engine.displays.first {
                    Label(display.name, systemImage: "display").foregroundStyle(.secondary)
                }
                currentWallpaper
                if case .display(let id) = target,
                   library.assignments.contains(where: { $0.displayIdentity.persistentID == id.rawValue && $0.rotation != nil }) {
                    HStack {
                        if let date = rotation.nextChange[id] {
                            Text("Next at \(date, format: .dateTime.hour().minute())").font(.caption)
                        } else { Text("Rotation paused").font(.caption) }
                        Spacer()
                        Button("Next Wallpaper", systemImage: "forward.end") {
                            do { try rotation.advance(id); rotationError = nil }
                            catch { rotationError = error.localizedDescription }
                        }.disabled(rotation.nextChange[id] == nil)
                    }
                    if let message = rotationError ?? rotation.issues[id] { Text(message).font(.callout) }
                }
                Divider()
                Text("Quick Wallpapers").font(.subheadline.weight(.semibold))
                let choices = library.state.quickChoices(excluding: library.missingAssetIDs)
                if choices.isEmpty {
                    Text(library.wallpapers.isEmpty ? "Your library is empty." : "No available wallpapers.").foregroundStyle(.secondary)
                } else {
                    ScrollView(.horizontal) {
                        HStack(alignment: .top, spacing: 10) {
                            ForEach(choices) { wallpaper in
                                quickButton(wallpaper)
                            }
                        }
                        .padding(.vertical, 3)
                    }
                }
            }
            Divider()
            HStack {
                SettingsLink { Text("Settings…") }
                Button("Quit") { NSApp.terminate(nil) }
                Spacer()
                Button("Open Studio") {
                    openWindow(id: "main-control")
                    NSApp.activate(ignoringOtherApps: true)
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(14).frame(width: 382)
        .onChange(of: connected, initial: true) { _, ids in
            // A change in membership invalidates a previous multi-display choice.
            let membership = Set(ids)
            if lastConnected != membership {
                lastConnected = membership
                target = WallpaperDisplayTarget.soleDisplay(in: ids)
            }
        }
        .onChange(of: target) { _, _ in rotationError = nil }
        .environment(\.thumbnailRevision, library.thumbnailRevision)
    }

    private var currentWallpaper: some View {
        let ids = target?.destinations(in: connected) ?? []
        let assigned = ids.compactMap { engine.wallpaperAssignments[$0] }
            .compactMap { library.wallpaper(withID: $0.id) }
        let common = assigned.count == ids.count && Set(assigned.map(\.id)).count == 1 ? assigned.first : nil
        return HStack(spacing: 10) {
            if let common {
                WallpaperThumbnailView(thumbnailURL: thumbnailURL(common), settings: common.auroraSettings)
                    .frame(width: 96).clipShape(.rect(cornerRadius: 5))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("Current Wallpaper").font(.caption).foregroundStyle(.secondary)
                Text(common?.title ?? (ids.isEmpty ? "Choose a display" :
                    (assigned.isEmpty ? "Unassigned" : "Multiple assignments")))
                    .lineLimit(2)
            }
            Spacer()
            if !assigned.isEmpty, let target {
                Button {
                    guard Set(ids) == Set(target.destinations(in: connected)) else { return }
                    for id in ids where engine.wallpaperAssignments[id] != nil {
                        onClearWallpaper(id)
                    }
                } label: {
                    Label("Clear Wallpaper", systemImage: "xmark.circle")
                }
                .labelStyle(.iconOnly)
                .help("Clear wallpaper from the selected display or displays")
                .accessibilityHint("Keeps the wallpaper in your library")
            }
        }
    }

    private func quickButton(_ wallpaper: Wallpaper) -> some View {
        let presented = connected
        let destination = target
        let ids = destination?.destinations(in: connected) ?? []
        let applied = !ids.isEmpty && ids.allSatisfy { engine.wallpaperAssignments[$0]?.id == wallpaper.id }
        return Button {
            if destination == .allDisplays {
                guard Set(connected) == Set(presented) else { return }
                onClone(wallpaper.id)
                return
            }
            destination?.apply(wallpaper.id, connected: connected, presented: presented, using: onApply)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                WallpaperThumbnailView(thumbnailURL: thumbnailURL(wallpaper), settings: wallpaper.auroraSettings)
                    .clipShape(.rect(cornerRadius: 5))
                HStack(spacing: 3) {
                    if applied { Image(systemName: "checkmark").foregroundStyle(.tint) }
                    Text(wallpaper.title).lineLimit(1)
                }
                .font(.caption)
            }
            .frame(width: 96, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(ids.isEmpty || library.missingAssetIDs.contains(wallpaper.id))
        .accessibilityLabel("Apply \(wallpaper.title)")
        .accessibilityValue(applied ? "Applied" : "")
    }
}
