import SwiftUI

struct RotationEditor: View {
    let display: DisplayDescriptor
    @ObservedObject var library: WallpaperLibrary
    @ObservedObject var controller: WallpaperRotationController
    @Environment(\.dismiss) private var dismiss
    @State private var draft: WallpaperRotation
    @State private var failure: String?

    init(display: DisplayDescriptor, library: WallpaperLibrary, controller: WallpaperRotationController) {
        self.display = display
        self.library = library
        self.controller = controller
        _draft = State(initialValue: library.assignments.first {
            $0.displayIdentity.persistentID == display.id.rawValue
        }?.rotation ?? WallpaperRotation())
    }

    private var active: Bool {
        library.assignments.contains { $0.displayIdentity.persistentID == display.id.rawValue && $0.rotation != nil }
    }

    var body: some View {
        let candidates = draft.candidates(in: library.state, excluding: library.missingAssetIDs)
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading) {
                Text("Wallpaper Rotation").font(.title2.bold())
                Label(display.name, systemImage: "display").foregroundStyle(.secondary)
            }
            Form {
                Picker("Play from", selection: $draft.source) {
                    Text("All Wallpapers").tag(WallpaperRotation.Source.library)
                    Text("Favorites").tag(WallpaperRotation.Source.favorites)
                    ForEach(library.state.collections) { Text($0.name).tag(WallpaperRotation.Source.collection($0.id)) }
                }
                Picker("Change every", selection: $draft.interval) {
                    ForEach(WallpaperRotation.Interval.allCases, id: \.self) { interval in
                        Text(Duration.seconds(interval.rawValue * 60).formatted(.units(allowed: [.days, .hours, .minutes], width: .wide)))
                            .tag(interval)
                    }
                }
                Picker("Order", selection: $draft.shuffle) {
                    Text("By name").tag(false)
                    Text("Shuffle").tag(true)
                }.pickerStyle(.segmented)
            }
            if candidates.isEmpty {
                Label(draft.source == .favorites ? "Add a heart to a wallpaper in your library to include it here." :
                        "Add wallpapers to this source or choose a different one.", systemImage: "photo.stack")
                    .font(.callout)
            } else {
                Text(candidates.count == 1 ? "1 wallpaper available. Add another for a changing desktop." :
                     "\(candidates.count) wallpapers available").font(.callout).foregroundStyle(.secondary)
            }
            if let failure { Text(failure).foregroundStyle(.red) }
            HStack {
                if active { Button("Stop Rotation") { save(nil) } }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(active ? "Save Changes" : "Start Rotation") { save(draft) }
                    .keyboardShortcut(.defaultAction).disabled(candidates.isEmpty)
            }
        }.padding(22).frame(width: 420)
    }

    private func save(_ rotation: WallpaperRotation?) {
        do { try controller.configure(rotation, on: display.id); dismiss() }
        catch { failure = error.localizedDescription }
    }
}
