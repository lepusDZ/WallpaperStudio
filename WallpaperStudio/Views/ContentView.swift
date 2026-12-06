import SwiftUI

struct LibrarySelection {
    var wallpaperID: UUID?
    var previewID: UUID?

    mutating func select(_ id: UUID?) {
        if wallpaperID != id { previewID = nil }
        wallpaperID = id
    }
}

private struct PreviewIdentity: Hashable {
    let source: WallpaperSource
    let customVideo: Bool
    let loop: VideoAppearance.Loop?
}

struct ContentView: View {
    @ObservedObject var engine: WallpaperEngine
    @ObservedObject var library: WallpaperLibrary
    let onImport: () -> Void
    let onImportPackage: () -> Void
    let onDropFiles: ([URL]) -> Void
    let onDuplicate: (Wallpaper) -> Void
    let onReveal: (Wallpaper) -> Void
    let onExport: (Wallpaper) -> Void
    let onApply: (UUID, DisplayID) -> Void
    let onClear: (DisplayID) -> Void
    let onRemove: (UUID) -> Void
    let onScalingModeChange: (UUID, WallpaperScalingMode) -> Void
    let thumbnailURL: (Wallpaper) -> URL?
    let assetURL: (Wallpaper) throws -> URL

    @State private var sceneDraft: AuroraSettings?
    @State private var selection = LibrarySelection()
    @State private var query = ""
    @State private var sortByName = false
    @AppStorage("studio.showInspector") private var showInspector = true
    @State private var showDisplays = false
    @State private var requestedDisplay: DisplayDescriptor?
    @State private var pendingRemoval: Wallpaper?

    @State private var favoritesOnly = false
    @State private var editing: Wallpaper?
    @State private var editError: String?

    var body: some View {
        let items = library.state.visible(query: query, favoritesOnly: favoritesOnly, sortByName: sortByName)
        NavigationStack {
            libraryGrid(items)
                .dropDestination(for: URL.self, isEnabled: library.transferTask == nil) { urls, _ in
                    onDropFiles(urls)
                }
        }
        .searchable(text: $query, placement: .toolbar, prompt: "Search wallpapers")
        .inspector(isPresented: $showInspector) {
            Group {
                if let id = selection.wallpaperID, let wallpaper = library.wallpaper(withID: id) {
                    inspector(wallpaper)
                } else {
                    ContentUnavailableView("Select a Wallpaper", systemImage: "photo")
                }
            }
            .inspectorColumnWidth(min: 280, ideal: 330, max: 440)
        }
        .toolbar {
            Button("Displays", systemImage: "display.2") { showDisplays = true }
            if let task = library.transferTask {
                if let progress = library.importProgress {
                    Text(progress).font(.caption).foregroundStyle(.secondary)
                }
                Button("Cancel Transfer", systemImage: "xmark.circle") { task.cancel() }
            } else if !library.wallpapers.isEmpty {
                Menu("Add Wallpaper", systemImage: "plus") {
                    Button("Import Media…", action: onImport)
                    Button("Import Package…", action: onImportPackage)
                    Divider()
                    Button("Add Aurora Variant", action: addAurora)
                    Button("Add Tidal Lines", action: addWebDemo)
                }
            }
            SettingsLink { Label("Settings", systemImage: "gearshape") }
            Button("Wallpaper Details", systemImage: "sidebar.trailing") { showInspector.toggle() }
                .help("Show or hide wallpaper details")
        }
        .onChange(of: items.map(\.id), initial: true) { _, ids in
            if !ids.contains(where: { $0 == selection.wallpaperID }) { selection.select(ids.first) }
        }
        .onChange(of: selection.wallpaperID) { _, _ in sceneDraft = nil }
        .onChange(of: showInspector) { _, visible in
            if !visible {
                selection.previewID = nil
                sceneDraft = nil
            }
        }
        .onDisappear { selection.previewID = nil }
        .sheet(item: $library.importReport) { ImportSummary(report: $0) }
        .sheet(item: $editing) { item in
            WallpaperEditor(item: item) { title, author, tags in
                guard let current = library.wallpaper(withID: item.id), current.hasSameMedia(as: item)
                else { throw WallpaperImportError.unavailable }
                let edited = try library.edit(item.id, title: title, author: author, tags: tags)
                engine.updateWallpaper(edited)
            }
        }
        .alert("Could Not Save Library", isPresented: Binding(
            get: { editError != nil }, set: { if !$0 { editError = nil } }
        )) { Button("OK") {} } message: { Text(editError ?? "") }
        .sheet(isPresented: $showDisplays) { displaySheet }
        .alert("Remove “\(pendingRemoval?.title ?? "")”?", isPresented: Binding(
            get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }
        ), presenting: pendingRemoval) { wallpaper in
            Button("Remove", role: .destructive) { onRemove(wallpaper.id) }
            Button("Cancel", role: .cancel) {}
        } message: { wallpaper in
            if wallpaper.type == .aurora {
                Text("This clears its display assignments. You can add Aurora again at any time.")
            } else {
                Text("This removes the managed copy and clears its display assignments. Your original media is kept.")
            }
        }
        .environment(\.thumbnailRevision, library.thumbnailRevision)
    }

    private func libraryGrid(_ items: [Wallpaper]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                if library.wallpapers.isEmpty {
                    Text("Library").font(.headline)
                } else {
                    Picker("Show", selection: $favoritesOnly) {
                        Text("All").tag(false)
                        Text("Favorites").tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                    Spacer()
                    Picker("Sort by", selection: $sortByName) {
                        Text("Date added").tag(false)
                        Text("Name").tag(true)
                    }
                    .pickerStyle(.menu).fixedSize()
                }
            }
            .padding()
            if library.wallpapers.isEmpty {
                ContentUnavailableView {
                    Label("No Wallpapers", systemImage: "photo.on.rectangle")
                } actions: {
                    VStack(spacing: 10) {
                        HStack {
                            Button("Import Media…", action: onImport)
                            Button("Import Package…", action: onImportPackage)
                        }
                        Button("Add Aurora", action: addAurora)
                        Button("Add Tidal Lines", action: addWebDemo)
                    }
                    .disabled(library.transferTask != nil)
                }
            } else if items.isEmpty && favoritesOnly && query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                ContentUnavailableView("No Favorites", systemImage: "heart",
                                       description: Text("Select the heart on a wallpaper to add it here."))
            } else if items.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 205, maximum: 320), spacing: 12)], spacing: 12) {
                        ForEach(items) { wallpaper in
                            WallpaperLibraryCell(wallpaper: wallpaper, thumbnailURL: thumbnailURL(wallpaper),
                                selected: selection.wallpaperID == wallpaper.id,
                                applied: !assignedDisplays(wallpaper).isEmpty) {
                                selection.select(wallpaper.id)
                            }
                            .contextMenu {
                                Button("Show Details") {
                                    selection.select(wallpaper.id)
                                    showInspector = true
                                }
                                fileActions(wallpaper)
                            }
                        }
                    }
                    .padding([.horizontal, .bottom], 12)
                }
            }
        }
        .frame(minWidth: 370, maxWidth: .infinity, minHeight: 360, maxHeight: .infinity, alignment: .topLeading)
    }

    private func addWebDemo() {
        if let demo = library.wallpapers.first(where: { $0.bundledWebDemo == true }) {
            query = ""
            favoritesOnly = false
            selection.select(demo.id)
            selection.previewID = demo.id
            showInspector = true
        } else if let url = WebContent.demoURL {
            onDropFiles([url])
        } else {
            editError = "The bundled Tidal Lines package is missing."
        }
    }

    private func setWebProperties(_ value: WebProperties, for id: UUID) {
        do { engine.updateWallpaper(try library.updateWebProperties(value, for: id)) }
        catch { editError = error.localizedDescription }
    }

    private func addAurora() {
        do {
            let item = try library.addAurora()
            query = ""
            favoritesOnly = false
            requestedDisplay = nil
            selection.select(item.id)
            selection.previewID = item.id
            showInspector = true
        } catch { editError = error.localizedDescription }
    }

    private func assignedDisplays(_ wallpaper: Wallpaper) -> [DisplayDescriptor] {
        engine.displays.filter { engine.wallpaperAssignments[$0.id]?.id == wallpaper.id }
    }

    @ViewBuilder
    private func fileActions(_ wallpaper: Wallpaper) -> some View {
        let missing = library.missingAssetIDs.contains(wallpaper.id)
        Button(wallpaper.contentID == nil ? "Rename…" : "Edit Details…") { editing = wallpaper }
        Button(wallpaper.isFavorite ? "Remove from Favorites" : "Add to Favorites") { toggleFavorite(wallpaper) }
        if wallpaper.type != .aurora {
            Divider()
            Button("Show in Finder") { onReveal(wallpaper) }.disabled(missing)
            if wallpaper.type == .video && wallpaper.package == nil {
                Button("Duplicate") { onDuplicate(wallpaper) }.disabled(missing || library.transferTask != nil)
            }
        }
        Button("Export Package…") { onExport(wallpaper) }.disabled(missing || library.transferTask != nil)
        Divider()
        Button("Remove from Library…", role: .destructive) { pendingRemoval = wallpaper }
    }

    private func toggleFavorite(_ item: Wallpaper) {
        do { engine.updateWallpaper(try library.toggleFavorite(item.id)) }
        catch { editError = error.localizedDescription }
    }

    private func inspector(_ wallpaper: Wallpaper) -> some View {
        let missing = library.missingAssetIDs.contains(wallpaper.id)
        let displays = assignedDisplays(wallpaper)
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if selection.previewID == wallpaper.id, !missing,
                   let source = try? WallpaperSource(wallpaper, assetURL: assetURL) {
                    Color.black.aspectRatio(16.0 / 9, contentMode: .fit)
                        .overlay {
                            WallpaperPreview(source: source, webProperties: wallpaper.webProperties, videoAppearance: wallpaper.videoAppearance,
                                             scaling: wallpaper.scalingMode, auroraSettings: sceneDraft ?? wallpaper.auroraSettings, policy: engine.previewPolicy) { selection.previewID = nil }
                                .id(PreviewIdentity(source: source, customVideo: wallpaper.videoOverride != nil,
                                                    loop: wallpaper.videoAppearance.loop))
                        }
                    Button("Close Preview") { selection.previewID = nil }
                } else {
                    Button {
                        selection.previewID = wallpaper.id
                    } label: {
                        WallpaperThumbnailView(thumbnailURL: thumbnailURL(wallpaper), settings: wallpaper.auroraSettings)
                            .clipShape(.rect(cornerRadius: 6))
                            .overlay {
                                Image(systemName: "play.fill").foregroundStyle(.white)
                                    .padding(12).background(.black.opacity(0.7), in: Circle())
                            }
                    }
                    .buttonStyle(.plain).disabled(missing)
                    .accessibilityLabel("Preview \(wallpaper.title)")
                }
                HStack {
                    Text(wallpaper.title).font(.title2.bold()).textSelection(.enabled)
                    Spacer()
                    Button {
                        toggleFavorite(wallpaper)
                    } label: {
                        Image(systemName: wallpaper.isFavorite ? "heart.fill" : "heart")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(wallpaper.isFavorite ? "Remove from Favorites" : "Add to Favorites")
                    Menu { fileActions(wallpaper) } label: {
                        Label("Wallpaper Options", systemImage: "ellipsis.circle")
                    }
                    .menuStyle(.borderlessButton).labelStyle(.iconOnly).fixedSize()
                }
                if let author = wallpaper.author {
                    Text(author).font(.subheadline).textSelection(.enabled)
                }
                if !wallpaper.tags.isEmpty {
                    Text(wallpaper.tags.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(2).help(wallpaper.tags.joined(separator: ", "))
                }
                Text([wallpaper.type.displayName, wallpaper.originalFileExtension.uppercased()]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(.secondary)
                applyControl(wallpaper).disabled(missing)
                if missing {
                    Label("Media file missing. Restore the managed file or import a new copy.",
                          systemImage: "exclamationmark.triangle")
                }
                if wallpaper.type == .aurora {
                    if let scene = wallpaper.scenePackage {
                        LabeledContent("Package", value: scene.id)
                        LabeledContent("Revision", value: String(scene.revision))
                    }
                    AuroraControls(item: wallpaper, preview: { sceneDraft = $0 }) { settings in
                        do {
                            engine.updateWallpaper(try library.updateAurora(settings, for: wallpaper.id))
                            sceneDraft = nil
                        }
                        catch { editError = error.localizedDescription }
                    }
                    .id(wallpaper.id)
                } else if wallpaper.bundledWebDemo == true && wallpaper.type == .web {
                    let properties = wallpaper.webProperties
                    Stepper("Tempo: \(properties.tempo)", value: Binding(get: { properties.tempo }, set: {
                        setWebProperties(.init(tempo: $0, warm: properties.warm), for: wallpaper.id)
                    }), in: 1...4)
                    Toggle("Warm palette", isOn: Binding(get: { properties.warm }, set: {
                        setWebProperties(.init(tempo: properties.tempo, warm: $0), for: wallpaper.id)
                    }))
                    Button("Reset Web Appearance") {
                        setWebProperties(wallpaper.webDefaults ?? .standard, for: wallpaper.id)
                    }.disabled(wallpaper.webOverride == nil)
                } else {
                    if wallpaper.type == .web {
                        Text("Preview and desktop use the package cover. Imported web code is disabled.")
                            .font(.callout)
                    }
                    Divider()
                    Text("Appearance").font(.headline)
                    Picker("Scaling", selection: Binding(get: { wallpaper.scalingMode }, set: {
                        onScalingModeChange(wallpaper.id, $0)
                    })) {
                        ForEach(WallpaperScalingMode.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                if !displays.isEmpty {
                    Text("Applied to").font(.subheadline).foregroundStyle(.secondary)
                    ForEach(displays) { display in
                        Label(display.name, systemImage: "checkmark")
                        if wallpaper.type == .aurora {
                            DisclosureGroup("Appearance on " + display.name) {
                                let override = library.assignments.first {
                                    $0.wallpaperID == wallpaper.id && $0.displayIdentity.persistentID == display.id.rawValue
                                }?.auroraOverride
                                AuroraControls(settings: override ?? wallpaper.auroraSettings,
                                               resetEnabled: override != nil, resetTitle: "Use Library Appearance",
                                               save: { saveOverride($0, wallpaper: wallpaper, display: display.id) },
                                               reset: { saveOverride(nil, wallpaper: wallpaper, display: display.id) })
                            }
                        }
                        if let error = engine.playbackErrors[display.id] {
                            Label(error, systemImage: "exclamationmark.triangle").font(.caption)
                        }
                    }
                }
                if wallpaper.type == .video {
                    Divider()
                    VideoControls(item: wallpaper, assetURL: assetURL) { appearance in
                        engine.updateWallpaper(try library.updateVideoAppearance(appearance, for: wallpaper.id))
                    }
                    .id(wallpaper.id)
                    WallpaperDetails(item: wallpaper, assetURL: { try? assetURL($0) })
                        .id(wallpaper.assetRelativePath)
                }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func saveOverride(_ settings: AuroraSettings?, wallpaper: Wallpaper, display: DisplayID) {
        do {
            try library.updateAuroraOverride(settings, wallpaperID: wallpaper.id, displayID: display)
            engine.updateWallpaper(wallpaper)
        } catch { editError = error.localizedDescription }
    }

    @ViewBuilder
    private func applyControl(_ wallpaper: Wallpaper) -> some View {
        let ids = engine.displays.map(\.id)
        if let requestedDisplay {
            HStack {
                Text("Destination: \(requestedDisplay.name)").font(.caption)
                Spacer()
                Button("Cancel") { self.requestedDisplay = nil }
            }
            setButton(wallpaper, target: .display(requestedDisplay.id))
                .disabled(!ids.contains(requestedDisplay.id))
        } else if let target = WallpaperDisplayTarget.soleDisplay(in: ids) {
            setButton(wallpaper, target: target)
        } else {
            Menu {
                ForEach(engine.displays) { display in
                    Button(display.name) { apply(wallpaper, to: .display(display.id)) }
                }
                Divider()
                Button("All Displays") { apply(wallpaper, to: .allDisplays, presented: ids) }
            } label: {
                Text("Set Wallpaper").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).controlSize(.large).disabled(ids.isEmpty)
        }
    }

    private func setButton(_ wallpaper: Wallpaper, target: WallpaperDisplayTarget) -> some View {
        Button { apply(wallpaper, to: target) } label: {
            Text("Set Wallpaper").frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent).controlSize(.large)
    }

    private func apply(_ wallpaper: Wallpaper, to target: WallpaperDisplayTarget, presented: [DisplayID] = []) {
        target.apply(wallpaper.id, connected: engine.displays.map(\.id), presented: presented, using: onApply)
        requestedDisplay = nil
    }

    private var displaySheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Displays").font(.title2.bold())
            if engine.displays.isEmpty {
                ContentUnavailableView("No Connected Displays", systemImage: "display")
            } else {
                List(engine.displays) { display in
                    let wallpaper = engine.wallpaperAssignments[display.id].flatMap { library.wallpaper(withID: $0.id) }
                    HStack(spacing: 12) {
                        if let wallpaper {
                            WallpaperThumbnailView(thumbnailURL: thumbnailURL(wallpaper), settings: wallpaper.auroraSettings)
                                .frame(width: 72).clipShape(.rect(cornerRadius: 4))
                        } else {
                            Image(systemName: "display").frame(width: 72)
                        }
                        VStack(alignment: .leading) {
                            Text(display.name).font(.headline)
                            Text(wallpaper?.title ?? "Unassigned").foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Change Wallpaper") {
                            requestedDisplay = display
                            query = ""
                            favoritesOnly = false
                            if let wallpaper { selection.select(wallpaper.id) }
                            showInspector = true
                            showDisplays = false
                        }
                        Button("Clear Wallpaper") { onClear(display.id) }.disabled(wallpaper == nil)
                    }
                    .padding(.vertical, 5)
                }
            }
            HStack {
                Spacer()
                Button("Done") { showDisplays = false }.keyboardShortcut(.defaultAction)
            }
        }
        .padding().frame(width: 600, height: 340)
    }
}
