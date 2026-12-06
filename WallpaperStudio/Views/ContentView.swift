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
    let onRepair: (Wallpaper) -> Void
    let storage: WallpaperStorage
    let onBackup: () -> Void
    let onLayout: (DisplayLayoutCommand) throws -> Void
    let onRemoveMany: (Set<UUID>) -> Void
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

    @State private var section = LibrarySection.all
    @State private var aspect = LibraryAspect.any
    @State private var edge = 0
    @State private var showStorage = false
    @State private var typeFilter: WallpaperType?
    @AppStorage("studio.gridWidth") private var gridWidth = 205.0
    @State private var multi = false
    @State private var marks = Set<UUID>()
    @State private var name = ""
    @State private var profileName = ""
    @State private var confirmBatch = false
    @State private var undoEdit: (before: WallpaperLibraryState, after: WallpaperLibraryState)?
    @State private var editing: Wallpaper?
    @State private var editError: String?

    var body: some View {
        let items = library.state.items(in: section, query: query, type: typeFilter, aspect: aspect, minimumLongEdge: edge, sortByName: sortByName)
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
            marks.formIntersection(ids)
            if !ids.contains(where: { $0 == selection.wallpaperID }) { selection.select(ids.first) }
        }
        .onChange(of: multi) { _, enabled in if !enabled { marks.removeAll() } }
        .onChange(of: selection.wallpaperID) { _, _ in sceneDraft = nil }
        .onChange(of: showInspector) { _, visible in
            if !visible {
                selection.previewID = nil
                sceneDraft = nil
            }
        }
        .onDisappear { selection.previewID = nil }
        .sheet(item: $library.importReport) { ImportSummary(report: $0, retry: onDropFiles) }
        .sheet(item: $editing) { item in
            WallpaperEditor(item: item) { title, author, tags in
                guard let current = library.wallpaper(withID: item.id), current.hasSameMedia(as: item)
                else { throw WallpaperImportError.unavailable }
                let edited = try library.edit(item.id, title: title, author: author, tags: tags)
                engine.updateWallpaper(edited)
            }
        }
        .alert("Could Not Save Library", isPresented: Binding(
            get: { editError != nil && !showDisplays }, set: { if !$0 { editError = nil } }
        )) { Button("OK") {} } message: { Text(editError ?? "") }
        .sheet(isPresented: $showStorage) {
            LibraryStorageView(items: library.wallpapers, onBackup: onBackup, storage: storage)
        }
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
        .confirmationDialog("Remove the selected wallpapers and their managed files?", isPresented: $confirmBatch) {
            Button("Remove Selected", role: .destructive) { onRemoveMany(marks) }
        }
        .environment(\.thumbnailRevision, library.thumbnailRevision)
    }

    private func libraryGrid(_ items: [Wallpaper]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                if library.wallpapers.isEmpty {
                    Text("Library").font(.headline)
                } else {
                    Picker("Library", selection: $section) {
                        Text("All").tag(LibrarySection.all)
                        Text("Favorites").tag(LibrarySection.favorites)
                        Text("Recent").tag(LibrarySection.recent)
                        Text("Browse Starters").tag(LibrarySection.starters)
                        ForEach(library.state.collections) { Text($0.name).tag(LibrarySection.collection($0.id)) }
                    }.labelsHidden()
                    Menu("View") {
                        Picker("Type", selection: $typeFilter) {
                            Text("Any type").tag(nil as WallpaperType?)
                            ForEach(WallpaperType.allCases, id: \.self) { Text($0.displayName).tag(Optional($0)) }
                        }
                        Picker("Aspect", selection: $aspect) {
                            ForEach(LibraryAspect.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                        }
                        Picker("Longest edge", selection: $edge) {
                            Text("Any resolution").tag(0)
                            Text("At least 1920 px").tag(1920)
                            Text("At least 3840 px").tag(3840)
                        }
                        Button("Storage and Backup…") { showStorage = true }
                        Picker("Grid size", selection: $gridWidth) {
                            Text("Small").tag(150.0)
                            Text("Medium").tag(205.0)
                            Text("Large").tag(280.0)
                        }
                        Toggle("Select Multiple", isOn: $multi).keyboardShortcut("m", modifiers: [.command, .shift])
                    }
                    Spacer()
                    Picker("Sort by", selection: $sortByName) {
                        Text("Date added").tag(false)
                        Text("Name").tag(true)
                    }
                    .pickerStyle(.menu).fixedSize()
                }
            }
            .padding()
            if multi { batchBar(items) }
            if section == .starters {
                VStack(alignment: .leading) {
                    Button("Add Aurora Variant", action: addAurora)
                    Button("Browse Tidal Lines", action: addWebDemo)
                }.padding()
            } else if library.wallpapers.isEmpty {
                ContentUnavailableView {
                    Label("No Wallpapers", systemImage: "photo.on.rectangle")
                } description: {
                    Text("Imported media stays on this Mac. Use the menu bar to change or pause your wallpaper.")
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
            } else if items.isEmpty && section == .favorites && query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                ContentUnavailableView("No Favorites", systemImage: "heart",
                                       description: Text("Select the heart on a wallpaper to add it here."))
            } else if items.isEmpty && query.isEmpty {
                ContentUnavailableView("No Matching Wallpapers", systemImage: "photo.stack",
                                       description: Text("Choose another library section or adjust the filters in View."))
            } else if items.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: CGFloat(gridWidth), maximum: CGFloat(gridWidth * 1.55)), spacing: 12)], spacing: 12) {
                        ForEach(items) { wallpaper in
                            WallpaperLibraryCell(wallpaper: wallpaper, thumbnailURL: thumbnailURL(wallpaper),
                                selected: multi ? marks.contains(wallpaper.id) : selection.wallpaperID == wallpaper.id,
                                applied: !assignedDisplays(wallpaper).isEmpty) {
                                if multi {
                                    if !marks.insert(wallpaper.id).inserted { marks.remove(wallpaper.id) }
                                } else { selection.select(wallpaper.id) }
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

    private func resetFilters() {
        section = .all
        typeFilter = nil
        aspect = .any
        edge = 0
    }

    private func perform(_ action: () throws -> Void) {
        do { try action(); editError = nil } catch { editError = error.localizedDescription }
    }

    private func batch(_ edit: WallpaperLibrary.BatchEdit) {
        perform {
            let before = library.state
            try library.batchEdit(marks, edit: edit)
            undoEdit = (before, library.state)
        }
    }

    private func batchBar(_ items: [Wallpaper]) -> some View {
        HStack {
            Button("Select All") { marks = Set(items.map(\.id)) }.keyboardShortcut("a")
            Text("\(marks.count) selected")
            TextField("Tag or collection name", text: $name)
            Menu("Actions") {
                Button("Favorite") { batch(.favorite(true)) }
                Button("Unfavorite") { batch(.favorite(false)) }
                Button("Add Tag") { batch(.tag(name)) }
                Button("Create Collection") {
                    perform { section = .collection(try library.createCollection(name, members: marks)) }
                }
                ForEach(library.state.collections) { collection in
                    Menu(collection.name) {
                        Button("Add Selected") { batch(.membership(collection.id, true)) }
                        if case let .collection(current) = section, current != collection.id {
                            Button("Move Here") { batch(.move(from: current, to: collection.id)) }
                        }
                        Button("Remove Selected") { batch(.membership(collection.id, false)) }
                    }
                }
                Button("Delete Selected…", role: .destructive) { confirmBatch = true }
            }.disabled(marks.isEmpty)
            Button("Undo Edit") {
                if let undoEdit, library.state == undoEdit.after {
                    perform { try library.commit(undoEdit.before); self.undoEdit = nil }
                }
            }.disabled(undoEdit?.after != library.state)
        }.padding(.horizontal)
    }

    private func addWebDemo() {
        if let demo = library.wallpapers.first(where: { $0.bundledWebDemo == true }) {
            query = ""
            resetFilters()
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
            resetFilters()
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
        if missing {
            if wallpaper.package == nil {
                Button("Locate Original Media…") { onRepair(wallpaper) }
            } else {
                Button("Show Library for Package Recovery…", action: onBackup)
                    .help("Quit Wallpaper Studio and restore the missing package folder from your backup.")
            }
        }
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
                Button("Clone on All Displays") { perform { try onLayout(.clone(wallpaper.id)) } }
                if SpanGeometry.enabled {
                    Button("Span Across Displays") { perform { try onLayout(.span(wallpaper.id)) } }
                    .disabled(wallpaper.type == .web || SpanGeometry.viewports(engine.displays) == nil)
                }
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
                DisplayArrangement(displays: engine.displays)
                Text("Animated displays use independent playback clocks. Synchronization is best effort.")
                    .font(.caption).foregroundStyle(.secondary)
                List(engine.displays) { display in
                    let wallpaper = engine.wallpaperAssignments[display.id].flatMap { library.wallpaper(withID: $0.id) }
                    let assignment = library.assignments.first { $0.displayIdentity.persistentID == display.id.rawValue }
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
                        if wallpaper?.type == .video, assignment?.span == nil {
                            Menu("Crop") {
                                Button("Wallpaper Default") { perform { try onLayout(.crop(display.id, nil)) } }
                                ForEach([1.0, 1.5, 2.0, 3.0], id: \.self) { zoom in
                                    Button("\(zoom.formatted())×") { perform { try onLayout(.crop(display.id, zoom)) } }
                                }
                            }
                        }
                        if assignment?.span == nil && (wallpaper?.type == .video || wallpaper?.type == .image) {
                            Menu("Scaling") {
                                Button("Wallpaper Default") { perform { try onLayout(.scale(display.id, nil)) } }
                                ForEach(WallpaperScalingMode.allCases, id: \.self) { mode in
                                    Button(mode.displayName) { perform { try onLayout(.scale(display.id, mode)) } }
                                }
                            }
                        }
                        Button("Change Wallpaper") {
                            requestedDisplay = display
                            query = ""
                            resetFilters()
                            if let wallpaper { selection.select(wallpaper.id) }
                            showInspector = true
                            showDisplays = false
                        }
                        Button("Clear Wallpaper") { onClear(display.id) }.disabled(wallpaper == nil)
                    }
                    .padding(.vertical, 5)
                }
            }
            if let editError { Text(editError).foregroundStyle(.red) }
            HStack {
                Spacer()
                TextField("Profile name", text: $profileName)
                Button("Save Profile") { perform { try library.saveProfile(profileName) } }
                Menu("Layouts") {
                    ForEach(library.state.displayProfiles) { profile in
                        Menu(profile.name) {
                            Button("Apply") { perform { try onLayout(.profile(profile.id)) } }
                            Button("Rename to Entered Name") { perform { try library.saveProfile(profileName, renaming: profile.id) } }
                        }
                    }
                    Button("Restore Previous Layout") { perform { try onLayout(.restore) } }
                        .disabled(library.state.previousLayout == nil)
                    Button("Restore macOS Desktop on Connected Displays") { perform { try onLayout(.clearConnected) } }
                }
                Button("Done") { showDisplays = false }.keyboardShortcut(.defaultAction)
            }
        }
        .padding().frame(width: 800, height: 485)
    }
}
