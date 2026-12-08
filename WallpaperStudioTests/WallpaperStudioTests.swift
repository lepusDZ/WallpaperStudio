import AVFoundation
import Cocoa
import Darwin
import ServiceManagement
import Testing

@testable import WallpaperStudio

@MainActor
struct WallpaperStudioTests {

    // MARK: - Wallpaper Engine

    @Test
    func engineStartsStoppedWithoutVideo() throws {
        let engine = try isolatedEngine()

        #expect(engine.state == .stopped)
        #expect(engine.hasAnyWallpaperAssignment == false)
    }

    @Test
    func engineCannotStartWithoutVideo() throws {
        let engine = try isolatedEngine()
        defer { engine.shutdown() }

        let started = engine.start()

        #expect(started == false)
        #expect(engine.state == .stopped)
    }

    // MARK: - Renderer

    @Test
    func rendererRejectsMissingVideoFile() {
        let missingURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("mp4")

        #expect(
            throws: VideoWallpaperRendererError.self
        ) {
            try VideoWallpaperRenderer(
                sourceURL: missingURL
            )
        }
    }

    @Test
    func rendererStartsMuted() {
        let renderer = makeTestRenderer()

        #expect(renderer.isMuted)
    }

    @Test
    func rendererCreatesPlayerLayer() {
        let renderer = makeTestRenderer()

        #expect(
            renderer.playerLayer.player != nil
        )
    }

    @Test
    func rendererStopDisconnectsPlayer() {
        let renderer = makeTestRenderer()

        renderer.stop()

        #expect(
            renderer.playerLayer.player == nil
        )
    }

    @Test
    func rendererStopCanBeCalledRepeatedly() {
        let renderer = makeTestRenderer()

        renderer.stop()
        renderer.stop()
        renderer.stop()

        #expect(
            renderer.playerLayer.player == nil
        )
    }

    @Test
    func rendererLifecycleCanRepeatTwentyTimes() {
        for _ in 0..<20 {
            let renderer = makeTestRenderer()

            _ = VideoWallpaperView(
                frame: testFrame,
                renderer: renderer
            )

            renderer.play()
            renderer.pause()
            renderer.stop()

            #expect(
                renderer.playerLayer.player == nil
            )
        }
    }

    // MARK: - Scaling

    @Test
    func fillMapsToAspectFill() {
        #expect(
            WallpaperScalingMode.fill.avVideoGravity
                == .resizeAspectFill
        )
    }

    @Test
    func fitMapsToAspectFit() {
        #expect(
            WallpaperScalingMode.fit.avVideoGravity
                == .resizeAspect
        )
    }

    @Test
    func stretchMapsToResize() {
        #expect(
            WallpaperScalingMode.stretch.avVideoGravity
                == .resize
        )
    }

    @Test
    func videoViewUsesInitialScalingMode() {
        let renderer = makeTestRenderer()

        _ = VideoWallpaperView(
            frame: testFrame,
            renderer: renderer,
            scalingMode: .fit
        )

        #expect(
            renderer.playerLayer.videoGravity
                == .resizeAspect
        )
    }

    @Test
    func changingScalingModeUpdatesPlayerLayer() {
        let renderer = makeTestRenderer()

        let view = VideoWallpaperView(
            frame: testFrame,
            renderer: renderer
        )

        view.scalingMode = .stretch

        #expect(
            renderer.playerLayer.videoGravity
                == .resize
        )
    }

    // MARK: - Video View

    @Test
    func videoViewAttachesPlayerLayer() {
        let renderer = makeTestRenderer()

        let view = VideoWallpaperView(
            frame: testFrame,
            renderer: renderer
        )

        let containsPlayerLayer =
            view.layer?
                .sublayers?
                .contains {
                    $0 === renderer.playerLayer
                }
            ?? false

        #expect(containsPlayerLayer)
    }

    @Test
    func videoLayerMatchesViewBounds() {
        let renderer = makeTestRenderer()

        let view = VideoWallpaperView(
            frame: testFrame,
            renderer: renderer
        )

        view.layout()

        #expect(
            renderer.playerLayer.frame
                == view.bounds
        )
    }

    @Test
    func videoLayerResizesWithView() {
        let renderer = makeTestRenderer()

        let view = VideoWallpaperView(
            frame: testFrame,
            renderer: renderer
        )

        view.frame = NSRect(
            x: 0,
            y: 0,
            width: 2560,
            height: 1440
        )

        view.layout()

        #expect(
            renderer.playerLayer.frame
                == view.bounds
        )
    }

    // MARK: - Display Assignment

    @Test
    func displayMatchingUsesIDInsteadOfArrayIndex() {
        let macBookBefore = makeDisplay(
            id: "macbook",
            name: "Built-in Retina Display",
            x: 0
        )

        let lgBefore = makeDisplay(
            id: "lg-ultrafine",
            name: "LG UltraFine",
            x: 1470
        )

        // Same physical displays, but NSScreen-style array order changed.
        let currentDisplays = [
            lgBefore,
            macBookBefore
        ]

        let matches = DisplayAssignmentMatcher.match(
            previous: [
                macBookBefore,
                lgBefore
            ],
            current: currentDisplays
        )

        #expect(matches.count == 2)

        let matchedIDs = Set(
            matches.map {
                $0.current.id
            }
        )

        #expect(
            matchedIDs
                == Set([
                    macBookBefore.id,
                    lgBefore.id
                ])
        )

        for match in matches {
            #expect(
                match.previous.id
                    == match.current.id
            )
        }
    }

    @Test
    func reorderingDisplaysDoesNotCountAsTopologyChange() {
        let macBook = makeDisplay(
            id: "macbook",
            name: "Built-in Retina Display",
            x: 0
        )

        let lg = makeDisplay(
            id: "lg-ultrafine",
            name: "LG UltraFine",
            x: 1470
        )

        let change = DisplayTopologyChange.compare(
            previous: [
                macBook,
                lg
            ],
            current: [
                lg,
                macBook
            ]
        )

        #expect(change.added.isEmpty)
        #expect(change.removed.isEmpty)
        #expect(change.updated.isEmpty)
        #expect(change.hasChanges == false)
    }

    @Test
    func topologyDetectsNewDisplay() {
        let macBook = makeDisplay(
            id: "macbook",
            name: "Built-in Retina Display",
            x: 0
        )

        let lg = makeDisplay(
            id: "lg-ultrafine",
            name: "LG UltraFine",
            x: 1470
        )

        let change = DisplayTopologyChange.compare(
            previous: [
                macBook
            ],
            current: [
                macBook,
                lg
            ]
        )

        #expect(
            change.added.map(\.id)
                == [lg.id]
        )

        #expect(change.removed.isEmpty)
    }

    @Test
    func topologyDetectsRemovedDisplay() {
        let macBook = makeDisplay(
            id: "macbook",
            name: "Built-in Retina Display",
            x: 0
        )

        let lg = makeDisplay(
            id: "lg-ultrafine",
            name: "LG UltraFine",
            x: 1470
        )

        let change = DisplayTopologyChange.compare(
            previous: [
                macBook,
                lg
            ],
            current: [
                macBook
            ]
        )

        #expect(change.added.isEmpty)

        #expect(
            change.removed.map(\.id)
                == [lg.id]
        )
    }

    @Test
    func replacingDisplayProducesAddedAndRemovedIDs() {
        let macBook = makeDisplay(
            id: "macbook",
            name: "Built-in Retina Display",
            x: 0
        )

        let oldLG = makeDisplay(
            id: "old-lg",
            name: "Old LG",
            x: 1470
        )

        let newLG = makeDisplay(
            id: "new-lg",
            name: "New LG",
            x: 1470
        )

        let change = DisplayTopologyChange.compare(
            previous: [
                macBook,
                oldLG
            ],
            current: [
                newLG,
                macBook
            ]
        )

        #expect(
            change.added.map(\.id)
                == [newLG.id]
        )

        #expect(
            change.removed.map(\.id)
                == [oldLG.id]
        )

        #expect(change.updated.isEmpty)
    }

    @Test
    func topologyDetectsFrameChangeForSameDisplay() {
        let before = makeDisplay(
            id: "lg-ultrafine",
            name: "LG UltraFine",
            x: 1470,
            width: 2560,
            height: 1440
        )

        let after = makeDisplay(
            id: "lg-ultrafine",
            name: "LG UltraFine",
            x: -3008,
            width: 3008,
            height: 1692
        )

        let change = DisplayTopologyChange.compare(
            previous: [
                before
            ],
            current: [
                after
            ]
        )

        #expect(change.added.isEmpty)
        #expect(change.removed.isEmpty)
        #expect(change.updated.count == 1)

        let update = change.updated[0]

        #expect(
            update.previous.id
                == update.current.id
        )

        #expect(
            update.current.logicalFrame
                == after.logicalFrame
        )
    }

    @Test
    func topologyDetectsScaleFactorChangeForSameDisplay() {
        let before = makeDisplay(
            id: "lg-ultrafine",
            name: "LG UltraFine",
            x: 1470,
            backingScaleFactor: 1
        )

        let after = makeDisplay(
            id: "lg-ultrafine",
            name: "LG UltraFine",
            x: 1470,
            backingScaleFactor: 2
        )

        let change = DisplayTopologyChange.compare(
            previous: [
                before
            ],
            current: [
                after
            ]
        )

        #expect(change.added.isEmpty)
        #expect(change.removed.isEmpty)
        #expect(change.updated.count == 1)

        #expect(
            change.updated[0]
                .current
                .backingScaleFactor == 2
        )
    }

    @Test
    func displayIDsHaveDeterministicOrdering() {
        let first = DisplayID(
            rawValue: "display-a"
        )

        let second = DisplayID(
            rawValue: "display-b"
        )

        #expect(first < second)
    }

    // MARK: - Library Persistence

    @Test
    func wallpaperMetadataRoundTripsThroughJSON() throws {
        let createdAt = Date(
            timeIntervalSince1970: 1_800_000_000
        )

        let wallpaper = Wallpaper(
            id: UUID(
                uuidString:
                    "11111111-1111-1111-1111-111111111111"
            )!,
            title: "Mountains",
            assetRelativePath:
                "Library/11111111-1111-1111-1111-111111111111.mp4",
            originalFilename:
                "mountains.mp4",
            originalFileExtension: "mp4",
            type: .video,
            scalingMode: .fit,
            createdAt: createdAt,
            updatedAt: createdAt
        )

        let state = WallpaperLibraryState(
            wallpapers: [wallpaper],
            assignments: [
                WallpaperDisplayAssignment(
                    displayIdentity:
                        DisplayIdentity(
                            persistentID: "display-a",
                            vendorID: 1,
                            modelID: 2,
                            serialNumber: 3,
                            name: "Display A"
                        ),
                    wallpaperID: wallpaper.id
                )
            ]
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let data = try encoder.encode(state)
        let decoded = try decoder.decode(
            WallpaperLibraryState.self,
            from: data
        )

        #expect(decoded == state)
    }

    @Test
    func wallpaperDecodeUsesSchemaDefaults() throws {
        let json = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "title": "Legacy Video",
          "assetRelativePath": "Library/legacy.mov"
        }
        """

        let wallpaper = try JSONDecoder().decode(
            Wallpaper.self,
            from: Data(json.utf8)
        )

        #expect(wallpaper.type == .video)
        #expect(wallpaper.scalingMode == .fill)
        #expect(wallpaper.originalFilename == "legacy.mov")
        #expect(wallpaper.originalFileExtension == "mov")
        #expect(
            wallpaper.createdAt
                == Date(timeIntervalSince1970: 0)
        )
        #expect(
            wallpaper.updatedAt
                == wallpaper.createdAt
        )
    }

    @Test
    func libraryStateDecodeDefaultsMissingCollections() throws {
        let state = try JSONDecoder().decode(
            WallpaperLibraryState.self,
            from: Data("{}".utf8)
        )

        #expect(
            state.schemaVersion
                == WallpaperLibraryState.currentSchemaVersion
        )
        #expect(state.wallpapers.isEmpty)
        #expect(state.assignments.isEmpty)
    }

    // MARK: - Display Reconnection

    @Test
    func reconnectUsesExactPersistentDisplayIDFirst() {
        let wallpaperID = UUID()

        let assignment = WallpaperDisplayAssignment(
            displayIdentity:
                DisplayIdentity(
                    persistentID: "lg-stable",
                    vendorID: 10,
                    modelID: 20,
                    serialNumber: 30,
                    name: "LG UltraFine"
                ),
            wallpaperID: wallpaperID
        )

        let display = makeDisplay(
            id: "lg-stable",
            name: "LG UltraFine",
            x: 1470,
            vendorID: 999,
            modelID: 999,
            serialNumber: 999
        )

        let matches = DisplayReconnectMatcher.match(
            assignments: [assignment],
            currentDisplays: [display]
        )

        #expect(matches.count == 1)
        #expect(matches[0].display.id == display.id)
    }

    @Test
    func reconnectFallsBackToHardwareIdentity() {
        let wallpaperID = UUID()

        let assignment = WallpaperDisplayAssignment(
            displayIdentity:
                DisplayIdentity(
                    persistentID: "old-lg-id",
                    vendorID: 100,
                    modelID: 200,
                    serialNumber: 300,
                    name: "LG UltraFine"
                ),
            wallpaperID: wallpaperID
        )

        let reconnectedLG = makeDisplay(
            id: "new-lg-id",
            name: "LG UltraFine",
            x: 1470,
            vendorID: 100,
            modelID: 200,
            serialNumber: 300
        )

        let matches = DisplayReconnectMatcher.match(
            assignments: [assignment],
            currentDisplays: [reconnectedLG]
        )

        #expect(matches.count == 1)
        #expect(matches[0].display.id == reconnectedLG.id)
    }

    @Test
    func absentKnownDisplayKeepsDormantAssignmentUnmatched() {
        let assignment = WallpaperDisplayAssignment(
            displayIdentity:
                DisplayIdentity(
                    persistentID: "known-lg",
                    vendorID: 100,
                    modelID: 200,
                    serialNumber: 300,
                    name: "LG UltraFine"
                ),
            wallpaperID: UUID()
        )

        let builtIn = makeDisplay(
            id: "macbook",
            name: "Built-in Retina Display",
            x: 0,
            vendorID: 1,
            modelID: 2,
            serialNumber: 3,
            isBuiltIn: true
        )

        let matches = DisplayReconnectMatcher.match(
            assignments: [assignment],
            currentDisplays: [builtIn]
        )

        #expect(matches.isEmpty)
    }

    @Test
    func unknownDisplayDoesNotReceiveAnotherDisplaysWallpaper() {
        let assignment = WallpaperDisplayAssignment(
            displayIdentity:
                DisplayIdentity(
                    persistentID: "known-lg",
                    vendorID: 100,
                    modelID: 200,
                    serialNumber: 300,
                    name: "LG UltraFine"
                ),
            wallpaperID: UUID()
        )

        let unknownDisplay = makeDisplay(
            id: "projector",
            name: "Projector",
            x: 1470,
            vendorID: 400,
            modelID: 500,
            serialNumber: 600
        )

        let matches = DisplayReconnectMatcher.match(
            assignments: [assignment],
            currentDisplays: [unknownDisplay]
        )

        #expect(matches.isEmpty)
    }

    @Test
    func ambiguousFallbackDoesNotGuessBetweenIdenticalDisplays() {
        let assignment = WallpaperDisplayAssignment(
            displayIdentity:
                DisplayIdentity(
                    persistentID: "old-display-id",
                    vendorID: 100,
                    modelID: 200,
                    serialNumber: 0,
                    name: "Office Display"
                ),
            wallpaperID: UUID()
        )

        let first = makeDisplay(
            id: "display-a",
            name: "Office Display",
            x: 1470,
            vendorID: 100,
            modelID: 200,
            serialNumber: 0
        )

        let second = makeDisplay(
            id: "display-b",
            name: "Office Display",
            x: 4030,
            vendorID: 100,
            modelID: 200,
            serialNumber: 0
        )

        let matches = DisplayReconnectMatcher.match(
            assignments: [assignment],
            currentDisplays: [first, second]
        )

        #expect(matches.isEmpty)
    }

    @Test
    func legacyAssignmentDecodeKeepsExactDisplayID() throws {
        let json = """
        {
          "displayID": "legacy-lg-id",
          "wallpaperID": "11111111-1111-1111-1111-111111111111"
        }
        """

        let assignment = try JSONDecoder().decode(
            WallpaperDisplayAssignment.self,
            from: Data(json.utf8)
        )

        #expect(
            assignment.displayIdentity.persistentID
                == "legacy-lg-id"
        )
        #expect(assignment.displayIdentity.vendorID == 0)
    }

    @Test
    func powerPolicyProfilesAndCaps() {
        let a = DisplayID(rawValue: "a"), b = DisplayID(rawValue: "b")
        var profiles = PerformanceProfiles()
        profiles.overrides[a.rawValue] = PerformanceProfile(frameRate: .fps20, pauseInLowPowerMode: true)
        func result(_ state: SystemState, _ display: DisplayID) -> PerformancePolicy {
            .evaluate(system: state, profile: profiles.profile(for: display),
                      globalPlaybackEnabled: true, displayPaused: false)
        }
        #expect(result(SystemState(), b) == .active(.source))
        #expect(result(SystemState(onBattery: true), b) == .reduced(.fps30))
        #expect(result(SystemState(onBattery: true), a) == .reduced(.fps20))
        #expect(result(SystemState(lowPowerMode: true), a) == .paused)
        #expect(result(SystemState(onBattery: true, lowPowerMode: true), b) == .reduced(.fps15))
        profiles.global.frameRate = .fps60
        #expect(result(SystemState(), b) == .active(.fps60))
        #expect(result(SystemState(onBattery: true), b) == .reduced(.fps30))
        profiles.global.frameRate = .fps15
        #expect(result(SystemState(onBattery: true), b) == .reduced(.fps15))
    }

    @Test
    func suspensionReasonsRecoverIndependently() {
        var state = SystemState(systemAsleep: true, screensAsleep: true, sessionInactive: true)
        func policy(enabled: Bool = true, paused: Bool = false) -> PerformancePolicy {
            .evaluate(system: state, profile: PerformanceProfile(), globalPlaybackEnabled: enabled, displayPaused: paused)
        }
        #expect(policy() == .paused)
        state.sessionInactive = false
        state.screensAsleep = false
        #expect(policy() == .paused)
        state.systemAsleep = false
        state.screensAsleep = true
        #expect(policy() == .paused)
        state.screensAsleep = false
        state.sessionInactive = true
        #expect(policy() == .paused)
        state.sessionInactive = false
        #expect(policy(enabled: false) == .paused)
        #expect(policy(paused: true) == .paused)
        #expect(policy() == .active(.source))
    }

    @Test
    func workspaceWakeCannotReactivateInactiveSession() {
        let center = NotificationCenter()
        let monitor = SystemStateMonitor(workspace: center)
        monitor.start()
        defer { monitor.stop() }
        center.post(name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        center.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        center.post(name: NSWorkspace.didWakeNotification, object: nil)
        #expect(monitor.state.screensAsleep && monitor.state.sessionInactive)
        center.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        #expect(monitor.state.sessionInactive)
        center.post(name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        #expect(!monitor.state.sessionInactive)
        monitor.stop()
        center.post(name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        #expect(!monitor.state.sessionInactive)
    }

    @Test
    func targetsOnlyApplyToPresentedDestinations() {
        let a = DisplayID(rawValue: "a"), b = DisplayID(rawValue: "b")
        let id = UUID()
        #expect(WallpaperDisplayTarget.soleDisplay(in: []) == nil)
        #expect(WallpaperDisplayTarget.soleDisplay(in: [a]) == .display(a))
        #expect(WallpaperDisplayTarget.soleDisplay(in: [a, b]) == nil)
        var calls: [DisplayID] = []
        func apply(_ target: WallpaperDisplayTarget, presented: [DisplayID], connected: [DisplayID]) {
            target.apply(id, connected: connected, presented: presented) { wallpaper, display in
                #expect(wallpaper == id)
                calls.append(display)
            }
        }
        apply(.display(a), presented: [a], connected: [b])
        apply(.allDisplays, presented: [a], connected: [a, b])
        apply(.allDisplays, presented: [], connected: [])
        #expect(calls.isEmpty)
        apply(.allDisplays, presented: [a, b], connected: [b, a])
        #expect(calls == [b, a])
    }

    @Test
    func changingOrClearingLibrarySelectionEndsPreview() {
        let a = UUID(), b = UUID()
        var selection = LibrarySelection(wallpaperID: a, previewID: a)
        selection.select(a)
        #expect(selection.previewID == a)
        selection.select(b)
        #expect(selection.wallpaperID == b && selection.previewID == nil)
        selection.previewID = b
        selection.select(nil)
        #expect(selection.wallpaperID == nil && selection.previewID == nil)
    }

    @Test
    func dormantFallbackCannotStealExactMatch() {
        let screen = makeDisplay(id: "live", name: "Monitor", x: 0, vendorID: 1, modelID: 2, serialNumber: 3)
        let dormant = WallpaperDisplayAssignment(displayIdentity: DisplayIdentity(
            persistentID: "old", vendorID: 1, modelID: 2, serialNumber: 3), wallpaperID: UUID())
        let exact = WallpaperDisplayAssignment(displayIdentity: DisplayIdentity(display: screen), wallpaperID: UUID())
        let result = DisplayReconnectMatcher.match(assignments: [dormant, exact], currentDisplays: [screen])
        #expect(result.map(\.assignment) == [exact])
    }

    @Test
    func recycledDisplayNumberCannotRestoreSeriallessExternalMonitor() {
        let screen = makeDisplay(id: "fallback-1-2-0-7", name: "Office", x: 0, vendorID: 1, modelID: 2)
        let assignment = WallpaperDisplayAssignment(displayIdentity: DisplayIdentity(display: screen), wallpaperID: UUID())
        #expect(DisplayReconnectMatcher.match(assignments: [assignment], currentDisplays: [screen]).isEmpty)
    }

    @Test
    func assignmentsSurviveReloadMissingMediaAndIndependentClear() async throws {
        let storage = try temporaryStorage()
        defer { try? FileManager.default.removeItem(at: storage.rootURL) }
        let persistence = WallpaperLibraryPersistence(metadataURL: storage.metadataURL)
        let library = WallpaperLibrary(persistence: persistence)
        let a = makeDisplay(id: "a", name: "Office", x: 0, vendorID: 1, modelID: 2)
        let b = makeDisplay(id: "b", name: "Office", x: 100, vendorID: 1, modelID: 2)
        let source = storage.rootURL.appendingPathComponent("original.mov")
        let bytes = Data([1, 2, 3])
        try bytes.write(to: source)
        let wallpaperID = UUID()
        let copy = try await storage.importMedia(from: source, wallpaperID: wallpaperID)
        let wallpaper = fixture(id: wallpaperID, path: copy.relativePath)
        try library.finishImport(wallpaper, in: storage)
        try library.assign(wallpaperID: wallpaper.id, to: a)
        try library.assign(wallpaperID: wallpaper.id, to: b)
        let restored = WallpaperLibrary(persistence: persistence)
        restored.load()
        #expect(restored.assignments.map(\.displayIdentity.persistentID) == ["a", "b"])
        let managed = try storage.assetURL(for: wallpaper)
        try FileManager.default.removeItem(at: managed)
        restored.refreshMissingAssets(in: storage)
        #expect(restored.missingAssetIDs == [wallpaper.id])
        #expect(restored.assignments.count == 2)
        try bytes.write(to: managed)
        restored.refreshMissingAssets(in: storage)
        #expect(restored.missingAssetIDs.isEmpty)
        try restored.clearAssignment(for: a)
        #expect(persistence.load().assignments.map(\.displayIdentity.persistentID) == ["b"])
        let removed = try restored.remove(wallpaperID: wallpaper.id)
        try restored.removeFiles(for: removed, in: storage)
        #expect(persistence.load().assignments.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: managed.path))
        #expect(try Data(contentsOf: source) == bytes)
    }

    @Test
    func removingOneLegacyReferenceKeepsSharedMedia() throws {
        let storage = try temporaryStorage()
        defer { try? FileManager.default.removeItem(at: storage.rootURL) }
        let library = WallpaperLibrary(persistence: .init(metadataURL: storage.metadataURL))
        let first = fixture(path: "Library/legacy.mov"), second = fixture(path: first.assetRelativePath)
        try library.add(first)
        try library.add(second)
        let url = try storage.assetURL(for: first)
        try Data([8]).write(to: url)
        try library.removeFiles(for: library.remove(wallpaperID: first.id), in: storage)
        #expect(try Data(contentsOf: url) == Data([8]))
        try library.removeFiles(for: library.remove(wallpaperID: second.id), in: storage)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test
    func metadataFailureRollsBackManagedImport() async throws {
        let storage = try temporaryStorage()
        defer { try? FileManager.default.removeItem(at: storage.rootURL) }
        let source = storage.rootURL.appendingPathComponent("source.mov")
        try Data([1]).write(to: source)
        let id = UUID()
        let copy = try await storage.importMedia(from: source, wallpaperID: id)
        let wallpaper = fixture(id: id, path: copy.relativePath)
        let thumb = try storage.writableThumbnailURL(for: id)
        try Data([2]).write(to: thumb)
        // An ordinary file cannot contain a child metadata file.
        let library = WallpaperLibrary(persistence: .init(metadataURL: source.appendingPathComponent("state")))
        #expect(throws: (any Error).self) { try library.finishImport(wallpaper, in: storage) }
        #expect(library.wallpapers.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: storage.libraryURL.path).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: thumb.path))
        #expect(try Data(contentsOf: source) == Data([1]))
    }

    @Test
    func corruptMetadataIsPreservedAcrossRepeatedRecovery() throws {
        let storage = try temporaryStorage()
        defer { try? FileManager.default.removeItem(at: storage.rootURL) }
        let persistence = WallpaperLibraryPersistence(metadataURL: storage.metadataURL)
        for bytes in [Data([1]), Data([2])] {
            try bytes.write(to: storage.metadataURL)
            #expect(persistence.load().wallpapers.isEmpty)
            #expect(!FileManager.default.fileExists(atPath: storage.metadataURL.path))
        }
        let backups = try FileManager.default.contentsOfDirectory(at: storage.rootURL, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("Library.corrupt-") }
        #expect(try Set(backups.map { try Data(contentsOf: $0) }) == Set([Data([1]), Data([2])]))
        let state = WallpaperLibraryState(wallpapers: [fixture(path: "Library/legacy.mov")])
        try persistence.save(state)
        #expect(persistence.load() == state)
    }

    @Test
    func unsafePathsCannotReadOrRemoveOtherFiles() throws {
        let storage = try temporaryStorage()
        defer { try? FileManager.default.removeItem(at: storage.rootURL) }
        let original = storage.rootURL.appendingPathComponent("original.mov")
        try Data([9]).write(to: original)
        let link = storage.libraryURL.appendingPathComponent("linked.mov")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: original)
        let directory = storage.libraryURL.appendingPathComponent("folder")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        for path in ["Library/../original.mov", original.path, "Library", "Library/folder",
                     "Library/linked.mov", "Library/\(UUID().uuidString).mov"] {
            let wallpaper = fixture(path: path)
            #expect(throws: WallpaperStorageError.self) { try storage.assetURL(for: wallpaper) }
            #expect(throws: WallpaperStorageError.self) { try storage.removeAsset(for: wallpaper) }
        }
        try FileManager.default.removeItem(at: storage.libraryURL)
        try FileManager.default.createSymbolicLink(at: storage.libraryURL, withDestinationURL: storage.rootURL)
        #expect(throws: WallpaperStorageError.self) {
            try storage.removeAsset(for: fixture(path: "Library/original.mov"))
        }
        #expect(try Data(contentsOf: original) == Data([9]))
    }

    @Test
    func missingMediaAndRetryStayScopedToTheAssignedDisplay() throws {
        let storage = try temporaryStorage()
        defer { try? FileManager.default.removeItem(at: storage.rootURL) }
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        let engine = WallpaperEngine(wallpaperStorage: storage, defaults: defaults)
        defer { engine.shutdown() }
        let a = makeDisplay(id: "a", name: "A", x: 0), b = makeDisplay(id: "b", name: "B", x: 100)
        engine.handleTopologyChange(.compare(previous: [], current: [a, b]))
        let first = fixture(path: "Library/first.mov"), second = fixture(path: "Library/second.mov")
        #expect(engine.assignWallpaper(first, to: a.id))
        #expect(engine.assignWallpaper(second, to: b.id))
        engine.assetsDidDisappear([first.id])
        #expect(Set(engine.playbackErrors.keys) == [a.id])
        #expect(engine.wallpaperAssignments[b.id] == second)
        _ = engine.assignWallpaper(first, to: a.id, retryFailure: false)
        #expect(engine.playbackErrors[a.id] != nil)
        engine.assetsDidDisappear([second.id])
        _ = engine.assignWallpaper(first, to: a.id)
        #expect(Set(engine.playbackErrors.keys) == [b.id])
        engine.handleTopologyChange(.compare(previous: [a, b], current: [a]))
        #expect(engine.playbackErrors.isEmpty)
        #expect(engine.wallpaperAssignments == [a.id: first])
    }

    private final class BundleMarker: NSObject {}

    private func videoFixture() throws -> URL {
        try #require(Bundle(for: BundleMarker.self).url(forResource: "loop-fixture", withExtension: "mp4"))
    }

    private func preparedQueue(_ renderer: VideoWallpaperRenderer) async throws -> AVQueuePlayer {
        let queue = try #require(renderer.playerLayer.player as? AVQueuePlayer)
        renderer.play()
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(8))
        while queue.currentItem == nil && clock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        _ = try #require(queue.currentItem)
        renderer.pause()
        return queue
    }

    @Test
    func replicaFailureStopsOnlyItsOwnerAndFreshRendererCanRetry() async throws {
        let url = try videoFixture()
        let first = try VideoWallpaperRenderer(sourceURL: url)
        let second = try VideoWallpaperRenderer(sourceURL: url)
        defer { first.stop(); second.stop() }
        var failures = 0
        first.onFailure = { _ in failures += 1 }
        let queue = try await preparedQueue(first)
        let other = try await preparedQueue(second)
        let failedItem = try #require(queue.currentItem)
        let name = AVPlayerItem.failedToPlayToEndTimeNotification
        NotificationCenter.default.post(name: name, object: failedItem)
        #expect(failures == 1)
        #expect(first.playerLayer.player == nil && queue.items().isEmpty)
        #expect(second.playerLayer.player === other && !other.items().isEmpty)
        let retry = try VideoWallpaperRenderer(sourceURL: url)
        defer { retry.stop() }
        let recovered = try await preparedQueue(retry)
        NotificationCenter.default.post(name: name, object: failedItem)
        #expect(failures == 1)
        #expect(retry.playerLayer.player === recovered && !recovered.items().isEmpty)
    }

    @Test
    func thumbnailRevisionCannotServeRemovedImage() async throws {
        let storage = try temporaryStorage()
        defer { try? FileManager.default.removeItem(at: storage.rootURL) }
        let url = try storage.writableThumbnailURL(for: UUID())
        try await VideoThumbnailGenerator().generate(from: videoFixture(), to: url)
        let cache = ThumbnailCache()
        let original = await cache.image(at: url, revision: 0)
        #expect(original != nil)
        try FileManager.default.removeItem(at: url)
        let refreshed = await cache.image(at: url, revision: 1)
        #expect(refreshed == nil)
    }

    @Test
    func releasingFullscreenOnlyClearsItsOwnSuspensionReason() {
        var system = SystemState(systemAsleep: true, screensAsleep: true, sessionInactive: true, lowPowerMode: true)
        let profile = PerformanceProfile(pauseInLowPowerMode: true)
        func policy(_ covered: Bool, enabled: Bool = true, internalPause: Bool = false) -> PerformancePolicy {
            .evaluate(system: system, profile: profile, globalPlaybackEnabled: enabled,
                      displayPaused: internalPause, fullscreenCovered: covered)
        }
        #expect(policy(true) == .paused)
        #expect(policy(false) == .paused)
        system.systemAsleep = false
        system.screensAsleep = false
        #expect(policy(false) == .paused)
        system.sessionInactive = false
        #expect(policy(false) == .paused)
        system.lowPowerMode = false
        #expect(policy(true) == .paused)
        #expect(policy(false, enabled: false) == .paused)
        #expect(policy(false, internalPause: true) == .paused)
        #expect(policy(false) == .active(.source))
    }

    @Test
    func fullscreenHoldIsPerDisplayAndExpiresAcrossReconnect() throws {
        let engine = try isolatedEngine()
        defer { engine.shutdown() }
        let a = makeDisplay(id: "external", name: "External", x: 1500)
        let b = makeDisplay(id: "builtin", name: "Built-in", x: 0)
        engine.handleTopologyChange(.compare(previous: [], current: [a, b]))
        let wallpaper = fixture(path: "Library/test.mov")
        _ = engine.assignWallpaper(wallpaper, to: a.id)
        _ = engine.assignWallpaper(wallpaper, to: b.id)
        engine.updateFullscreenCoverage([a.id])
        #expect(engine.policy(for: a.id, enabled: true) == .paused)
        #expect(engine.policy(for: b.id, enabled: true) == .active(.source))
        engine.handleTopologyChange(.compare(previous: [a, b], current: [b]))
        engine.updateFullscreenCoverage([a.id])
        engine.handleTopologyChange(.compare(previous: [b], current: [b, a]))
        #expect(engine.policy(for: a.id, enabled: true) == .active(.source))
        #expect(engine.policy(for: b.id, enabled: false) == .paused)
    }

    @Test
    func changingRendererKeepsDisplayCoverageAndRestoresTheSavedAssignment() throws {
        let engine = try isolatedEngine()
        let storage = try temporaryStorage()
        defer {
            engine.shutdown()
            try? FileManager.default.removeItem(at: storage.rootURL)
        }
        let display = makeDisplay(id: "external", name: "External", x: 0)
        engine.handleTopologyChange(.compare(previous: [], current: [display]))
        let library = WallpaperLibrary(persistence: .init(metadataURL: storage.metadataURL))
        let video = fixture(path: "Library/movie.mov")
        let aurora = try library.addAurora()
        try library.assign(wallpaperID: aurora.id, to: display)
        library.load()
        #expect(library.assignments.map(\.wallpaperID) == [aurora.id])

        _ = engine.assignWallpaper(video, to: display.id)
        engine.updateFullscreenCoverage([display.id])
        _ = engine.assignWallpaper(aurora, to: display.id)
        #expect(engine.policy(for: display.id, enabled: true) == .paused)
        _ = engine.assignWallpaper(video, to: display.id)
        #expect(engine.policy(for: display.id, enabled: true) == .paused)
        engine.updateFullscreenCoverage([])
        #expect(engine.policy(for: display.id, enabled: true) == .active(.source))
        _ = try library.remove(wallpaperID: aurora.id)
        #expect(library.assignments.isEmpty)
    }

    private func isolatedEngine() throws -> WallpaperEngine {
        let storage = WallpaperStorage(rootURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        return WallpaperEngine(wallpaperStorage: storage, defaults: defaults)
    }

    private func temporaryStorage() throws -> WallpaperStorage {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let storage = WallpaperStorage(rootURL: root)
        try storage.prepareDirectories()
        return storage
    }

    private func fixture(id: UUID = UUID(), path: String) -> Wallpaper {
        let date = Date(timeIntervalSince1970: 100)
        return Wallpaper(id: id, title: "Video", assetRelativePath: path, originalFilename: "original.mov",
                         originalFileExtension: "mov", createdAt: date, updatedAt: date)
    }

    // MARK: - Helpers

    private var testFrame: NSRect {
        NSRect(
            x: 0,
            y: 0,
            width: 1920,
            height: 1080
        )
    }

    private func makeTestRenderer()
        -> VideoWallpaperRenderer {

        let asset = AVMutableComposition()

        let playerItem = AVPlayerItem(
            asset: asset
        )

        return VideoWallpaperRenderer(
            playerItem: playerItem,
            sourceName: "test-video"
        )
    }

    private func makeDisplay(
        id: String,
        name: String,
        x: CGFloat,
        y: CGFloat = 0,
        width: CGFloat = 1470,
        height: CGFloat = 956,
        backingScaleFactor: CGFloat = 2,
        vendorID: UInt32 = 0,
        modelID: UInt32 = 0,
        serialNumber: UInt32 = 0,
        isBuiltIn: Bool = false
    ) -> DisplayDescriptor {

        DisplayDescriptor(
            id: DisplayID(
                rawValue: id
            ),
            name: name,
            logicalFrame: CGRect(
                x: x,
                y: y,
                width: width,
                height: height
            ),
            backingScaleFactor:
                backingScaleFactor,
            pixelWidth:
                Int(
                    width
                    * backingScaleFactor
                ),
            pixelHeight:
                Int(
                    height
                    * backingScaleFactor
                ),
            currentRefreshRate: 60,
            minimumRefreshRate: 60,
            maximumRefreshRate: 60,
            maximumFramesPerSecond: 60,
            vendorID: vendorID,
            modelID: modelID,
            serialNumber: serialNumber,
            isBuiltIn: isBuiltIn
        )
    }
}

#if DEBUG
struct FullscreenEvidenceTests {
    private typealias E = FullscreenEvidence
    private let main = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private let left = CGRect(x: -1920, y: -180, width: 1920, height: 1080)

    private func display(_ bounds: CGRect, id: UInt32 = 1, surface: E.Surface = .occluded,
                         mirrored: Bool = false) -> E.Display {
        .init(id: id, bounds: bounds, mirrored: mirrored, surface: surface)
    }

    private func window(_ bounds: CGRect, id: UInt32 = 9, owner: Int32 = 42,
                        normal: Bool = true, alpha: Double = 1) -> E.Window {
        .init(id: id, owner: owner, bounds: bounds, normalLevel: normal, alpha: alpha)
    }

    private func verdict(_ target: E.Display, _ windows: [E.Window]?, others: [E.Display] = [],
                         active: Int32? = 42, fullscreen: Bool = true) -> E.Verdict {
        E.classify(target, among: others + [target], windows: windows,
                   activePID: active, fullscreenPresentation: fullscreen)
    }

    @Test func visibleWallpaperVetoesEvenExactGeometryAndPresentation() {
        #expect(verdict(display(main, surface: .visible), [window(main)]) == .wallpaperVisible)
        #expect(verdict(display(main, surface: .unavailable), [window(main)]) == .unknown("no-observable-wallpaper"))
    }

    @Test func maximizedBorderlessTiledAndRetinaPixelBoundsAreInsufficient() {
        let target = display(main)
        #expect(verdict(target, [window(main)], fullscreen: false) == .ambiguous("occlusion-without-fullscreen-signal"))
        let half = CGRect(x: 0, y: 0, width: 720, height: 900)
        let cases = [[window(main.insetBy(dx: 0, dy: 1))],
                     [window(half), window(half.offsetBy(dx: 720, dy: 0))],
                     [window(CGRect(x: 0, y: 0, width: 2880, height: 1800))],
                     [window(main.union(left))], [window(main, owner: 7)],
                     [window(main, normal: false)], [window(main, alpha: 0.99)]]
        for evidence in cases {
            #expect(verdict(target, evidence) == .ambiguous("front-window-mismatch"))
        }
    }

    @Test func foreignOverlayAndTransparentOverlayAreDistinguished() {
        let target = display(main)
        let panel = CGRect(x: 20, y: 10, width: 100, height: 50)
        let candidate = E.Verdict.candidate(.init(display: target, owner: 42, window: 9))
        #expect(verdict(target, [window(panel, owner: 7), window(main)]) == .ambiguous("front-window-mismatch"))
        #expect(verdict(target, [window(panel, owner: 7, alpha: 0), window(main)]) == candidate)
        #expect(verdict(target, [window(main), window(panel, owner: 7)]) == candidate)
    }

    @Test func negativeOriginsAndSharedEdgesAreClassifiedPerDisplay() {
        let a = display(main, surface: .visible), b = display(left, id: 2)
        let windows = [window(main, owner: 7), window(left)]
        #expect(verdict(a, windows, others: [b]) == .wallpaperVisible)
        #expect(verdict(b, windows, others: [a]) == .candidate(.init(display: b, owner: 42, window: 9)))
        let above = display(CGRect(x: 0, y: -1080, width: 1920, height: 1080), id: 3)
        #expect(verdict(above, [window(above.bounds)], others: [a]) ==
                .candidate(.init(display: above, owner: 42, window: 9)))
    }

    @Test func processWidePresentationCannotSelectBetweenTwoBrowserWindows() {
        let a = display(main), b = display(left, id: 2)
        let windows = [window(main), window(left, id: 10)]
        #expect(verdict(a, windows, others: [b]) == .ambiguous("active-app-on-multiple-displays"))
        #expect(verdict(b, windows, others: [a]) == .ambiguous("active-app-on-multiple-displays"))
    }

    @Test func mirrorOverlapAndIncompleteSnapshotsAbstain() {
        let target = display(main)
        #expect(verdict(display(main, mirrored: true), [window(main)]) == .ambiguous("mirrored-or-overlapping"))
        #expect(verdict(target, [window(main)], others: [display(main, id: 2)]) == .ambiguous("mirrored-or-overlapping"))
        #expect(verdict(target, nil) == .unknown("missing-evidence"))
        #expect(verdict(target, []) == .unknown("missing-evidence"))
        #expect(verdict(target, [window(main)], active: nil) == .unknown("missing-evidence"))
        #expect(verdict(target, [window(.null), window(main)]) == .unknown("invalid-window-metadata"))
        #expect(verdict(target, [window(main, alpha: .nan)]) == .unknown("invalid-window-metadata"))
        #expect(verdict(display(.zero), []) == .unknown("layout"))
        #expect(verdict(target, [window(left)]) == .unknown("no-intersecting-window"))
    }

    @Test @MainActor
    func livePolicyRequiresRepeatAndDropsMissingEvidence() async {
        let a = E.Candidate(display: display(main), owner: 42, window: 9)
        let b = E.Candidate(display: display(left, id: 2), owner: 73, window: 10)
        var samples: [FullscreenPolicyMonitor.Snapshot] = [[1: a, 2: b], [1: a], [:]]
        var published: [Set<UInt32>] = []
        let monitor = FullscreenPolicyMonitor(sample: {
            guard !samples.isEmpty else { Issue.record("Unexpected extra query"); return [:] }
            return samples.removeFirst()
        }, delay: { _ in }, publish: { published.append($0) })
        defer { monitor.stop() }
        monitor.invalidate()
        await monitor.pending?.value
        #expect(published == [[1]])
        monitor.invalidate(display: 2)
        await monitor.pending?.value
        #expect(published == [[1], []])
        #expect(samples.isEmpty)
    }

    @Test @MainActor
    func topologyChangeDuringSecondQueryRejectsTheOldWindow() async {
        let proof = E.Candidate(display: display(main), owner: 42, window: 9)
        var count = 0
        var published: [Set<UInt32>] = []
        weak var monitorDuringQuery: FullscreenPolicyMonitor?
        let monitor = FullscreenPolicyMonitor(sample: {
            count += 1
            if count == 2 { monitorDuringQuery?.invalidate() }
            return count <= 2 ? [1: proof] : [:]
        }, delay: { _ in }, publish: { published.append($0) })
        monitorDuringQuery = monitor
        monitor.invalidate()
        await monitor.pending?.value
        #expect(count == 3)
        #expect(published.isEmpty)
        monitor.stop()
    }

    @Test @MainActor
    func cancellingDuringConfirmationDiscardsLateQuery() async {
        let proof = E.Candidate(display: display(main), owner: 42, window: 9)
        let (entered, signal) = AsyncStream<Void>.makeStream()
        let (release, unblock) = AsyncStream<Void>.makeStream()
        var count = 0
        var published: [Set<UInt32>] = []
        let monitor = FullscreenPolicyMonitor(sample: {
            count += 1
            if count == 2 {
                signal.yield(())
                for await _ in release { break }
            }
            return [1: proof]
        }, delay: { _ in }, publish: { published.append($0) })
        monitor.invalidate()
        for await _ in entered { break }
        monitor.stop()
        unblock.yield(())
        await monitor.pending?.value
        monitor.invalidate()
        #expect(count == 2)
        #expect(published.isEmpty)
        #expect(monitor.pending == nil)
    }

    @Test func repeatRequiresSameOwnerWindowAndDisplay() {
        let target = display(main)
        let proof = E.Candidate(display: target, owner: 42, window: 9)
        let observed = verdict(target, [window(main)])
        #expect(observed.diagnostic(previous: nil) == "ambiguous/await-repeat")
        #expect(observed.diagnostic(previous: proof) == "fullscreen-candidate")
        #expect(verdict(target, [window(main, id: 10)]).diagnostic(previous: proof) == "ambiguous/await-repeat")
        #expect(verdict(target, [window(main, owner: 7)], active: 7).diagnostic(previous: proof) == "ambiguous/await-repeat")
        #expect(verdict(target, nil).diagnostic(previous: proof) == "unknown/missing-evidence")
    }
}
#endif

@MainActor
struct LoginItemPreferenceTests {
    // Keep every test away from the test host's real macOS login items.
    private final class Service {
        var status: SMAppService.Status = .notRegistered
        var requests: [Bool] = []
        var change: (Bool) throws -> Void = { _ in }

        @MainActor func preference() -> LoginItemPreference {
            LoginItemPreference(readStatus: { self.status }, changeRegistration: { enabled in
                self.requests.append(enabled)
                try self.change(enabled)
            })
        }
    }

    @Test func onlyEligibleRegistrationChecksTheToggle() {
        let service = Service()
        let preference = service.preference()
        for status in [SMAppService.Status.notRegistered, .enabled, .requiresApproval, .notFound] {
            service.status = status
            preference.refresh()
            #expect(preference.isEnabled == (status == .enabled))
            #expect(preference.canToggle == (status == .enabled || status == .notRegistered))
            #expect((preference.statusMessage != nil) == (status == .requiresApproval || status == .notFound))
        }
        #expect(service.requests.isEmpty)
    }

    @Test func registerThenUnregisterUsesObservedStatus() {
        let service = Service()
        let preference = service.preference()
        service.change = { [weak service] in service?.status = $0 ? .enabled : .notRegistered }
        preference.setEnabled(true)
        #expect(preference.isEnabled)
        preference.setEnabled(true)
        preference.setEnabled(false)
        #expect(!preference.isEnabled)
        #expect(preference.failure == nil)
        #expect(service.requests == [true, false])
    }

    @Test func approvalPendingRequestCanBeWithdrawn() {
        let service = Service()
        let preference = service.preference()
        service.change = { [weak service] in service?.status = $0 ? .requiresApproval : .notRegistered }
        preference.setEnabled(true)
        #expect(preference.status == .requiresApproval)
        #expect(!preference.isEnabled)
        #expect(preference.failure == nil)
        preference.setEnabled(true)
        preference.setEnabled(false)
        #expect(preference.status == .notRegistered)
        #expect(service.requests == [true, false])
    }

    @Test func failedRegistrationUsesTheStatusReportedAfterTheError() {
        let service = Service()
        let preference = service.preference()
        service.change = { _ in throw CocoaError(.fileWriteNoPermission) }
        preference.setEnabled(true)
        #expect(!preference.isEnabled)
        #expect(preference.failure != nil)

        service.change = { [weak service] _ in
            service?.status = .requiresApproval
            throw CocoaError(.fileWriteNoPermission)
        }
        preference.setEnabled(true)
        #expect(preference.status == .requiresApproval)
        #expect(!preference.isEnabled)
        #expect(preference.failure == nil)
    }

    @Test func failedRemovalKeepsEnabledStatusAndReportsError() {
        let service = Service()
        service.status = .enabled
        let preference = service.preference()
        service.change = { _ in throw CocoaError(.fileWriteNoPermission) }
        preference.setEnabled(false)
        #expect(preference.isEnabled)
        #expect(preference.failure != nil)
        service.status = .notRegistered
        preference.refresh()
        #expect(!preference.isEnabled)
        #expect(preference.failure == nil)
    }

    @Test func staleOrUnconfirmedRequestDoesNotInventSuccess() {
        let service = Service()
        let preference = service.preference()
        preference.setEnabled(true) // Simulated call returns without changing macOS status.
        #expect(!preference.isEnabled)
        #expect(preference.failure != nil)
        service.status = .enabled // Approved elsewhere before the next click.
        preference.setEnabled(true)
        #expect(preference.isEnabled)
        #expect(preference.failure == nil)
        #expect(service.requests == [true])
    }
}

extension WallpaperStudioTests {
    private typealias PackageError = PackageValidationError

    private var manifestFixture: String {
        """
        {
          "schemaVersion": 1, "id": "org.example.lake", "revision": 1,
          "title": "Lake", "author": "Example", "type": "video",
          "entrypoint": "content/loop.mp4", "preview": "cover.png",
          "tags": ["nature"], "minimumAppVersion": "0.1.0"
        }
        """
    }

    private func withPackage(_ test: (URL) throws -> Void) throws {
        let fm = FileManager.default
        let parent = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let root = parent.appendingPathComponent("Lake.wallpaperstudio", isDirectory: true)
        try fm.createDirectory(at: root.appendingPathComponent("content"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: parent) }
        try Data(manifestFixture.utf8).write(to: root.appendingPathComponent("manifest.json"))
        try fm.copyItem(at: videoFixture(), to: root.appendingPathComponent("content/loop.mp4"))
        let png = try #require(Data(base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAAAAABX3VL4AAAADklEQVR4nGNgYGBgYAAAAAYAAXKCmeoAAAAASUVORK5CYII="))
        try png.write(to: root.appendingPathComponent("cover.png"))
        try test(root)
    }

    @Test
    func validPackageReadsOnlyDeclaredFiles() throws {
        try withPackage { root in
            let result = try WallpaperPackage.load(at: root, appVersion: "0.1.0")
            #expect(result.id == "org.example.lake")
            #expect(result.revision == 1 && result.tags == ["nature"])
            #expect(result.entrypoint == "content/loop.mp4")
            let siblings = try FileManager.default.contentsOfDirectory(atPath: root.deletingLastPathComponent().path)
            #expect(siblings == ["Lake.wallpaperstudio"])
        }
    }

    @Test
    func packageSchemaIdentityAndVersionRules() throws {
        let cases: [(String, String, PackageError)] = [
            ("{", "!", .invalidManifest),
            ("\"schemaVersion\": 1", "\"schemaVersion\": 99", .unsupportedSchema),
            ("\"revision\": 1", "\"revision\": 0", .invalidMetadata),
            ("org.example.lake", "org..lake", .invalidID),
            ("org.example.lake", "org.-lake", .invalidID),
            ("org.example.lake", "00000000-0000-0000-0000-000000000000", .invalidID),
            ("org.example.lake", "org.Example", .invalidID),
            ("video", "web", .unsupportedType), ("video", "scene", .unsupportedType),
            ("0.1.0", "0.10.0", .newerAppRequired), ("0.1.0", "0.01.0", .invalidVersion),
            ("0.1.0", "0.1.0-beta", .invalidVersion),
            ("cover.png", "../cover.png", .invalidPath), ("cover.png", "cover.svg", .invalidPath)
        ]
        for (old, new, error) in cases {
            let data = Data(manifestFixture.replacingOccurrences(of: old, with: new).utf8)
            #expect(throws: error) { try WallpaperPackage.validate(data, appVersion: "0.9.0") }
        }
        let noTags = manifestFixture.replacingOccurrences(of: "\"tags\": [\"nature\"],", with: "")
        let result = try WallpaperPackage.validate(Data(noTags.utf8), appVersion: "0.10.0")
        #expect(result.tags == nil)
    }

    @Test
    func packageRejectsAmbiguousPaths() throws {
        for path in ["/tmp/a.mp4", "file:///a.mp4", "C:/a.mp4", "a\\\\b.mp4", "./a.mp4",
                     "a//b.mp4", "a/../b.mp4", "%2e%2e/a.mp4", "a\\u0000.mp4", "a.mov.exe",
                     "a/b/c/d/e/f/g/h/i.mp4", "café.mp4", "cafe\u{301}.mp4"] {
            let json = manifestFixture.replacingOccurrences(of: "content/loop.mp4", with: path)
            #expect(throws: PackageError.invalidPath) {
                try WallpaperPackage.validate(Data(json.utf8), appVersion: "0.1.0")
            }
        }
    }

    @Test
    func packageRejectsMissingFilesAndLinksAtEveryLevel() throws {
        let fm = FileManager.default
        for path in ["manifest.json", "content", "content/loop.mp4", "cover.png"] {
            try withPackage { root in
                let item = root.appendingPathComponent(path)
                let outside = root.deletingLastPathComponent().appendingPathComponent("outside")
                try fm.moveItem(at: item, to: outside)
                let error: PackageError = path == "manifest.json" ? .invalidManifest : .invalidTree
                #expect(throws: error) { try WallpaperPackage.load(at: root, appVersion: "0.1.0") }
                try fm.createSymbolicLink(at: item, withDestinationURL: outside)
                #expect(throws: error) { try WallpaperPackage.load(at: root, appVersion: "0.1.0") }
                #expect(fm.fileExists(atPath: outside.path))
            }
        }
        try withPackage { root in
            let alias = root.deletingLastPathComponent().appendingPathComponent("Alias.wallpaperstudio")
            try fm.createSymbolicLink(at: alias, withDestinationURL: root)
            #expect(throws: PackageError.invalidRoot) { try WallpaperPackage.load(at: alias, appVersion: "0.1.0") }
            let extra = root.appendingPathComponent("hidden")
            try fm.createSymbolicLink(at: extra, withDestinationURL: root)
            #expect(throws: PackageError.invalidTree) { try WallpaperPackage.load(at: root, appVersion: "0.1.0") }
            try fm.removeItem(at: extra)
            try fm.linkItem(at: root.appendingPathComponent("cover.png"),
                            to: root.deletingLastPathComponent().appendingPathComponent("outside"))
            #expect(throws: PackageError.invalidTree) { try WallpaperPackage.load(at: root, appVersion: "0.1.0") }
        }
    }

    @Test
    func packageRejectsInvalidMediaAndOversizedInputs() throws {
        let wide = try #require(Data(base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAIAEAAAABCAAAAAC84hSCAAAAH0lEQVR4nO3BAQ0AAADCoPdPbQ43oAAAAAAAAACAfwMgAgABp80LZwAAAABJRU5ErkJggg=="))
        let cases: [(String, Data, PackageError)] = [
            ("manifest.json", Data(repeating: 32, count: 65537), .invalidManifest),
            ("content/loop.mp4", Data(repeating: 1, count: 32), .invalidVideo),
            ("cover.png", Data([1, 2]), .invalidPreview),
            ("cover.png", wide, .invalidPreview),
            ("cover.png", Data(repeating: 1, count: 8 * 1024 * 1024 + 1), .invalidPreview)
        ]
        for (path, bytes, error) in cases {
            try withPackage { root in
                try bytes.write(to: root.appendingPathComponent(path))
                #expect(throws: error) { try WallpaperPackage.load(at: root, appVersion: "0.1.0") }
            }
        }
    }

    @Test
    func packageRejectsSpecialFilesAndCaseAliases() throws {
        let fm = FileManager.default
        try withPackage { root in
            let video = root.appendingPathComponent("content/loop.mp4")
            try fm.removeItem(at: video)
            try #require(mkfifo(video.path, 0o600) == 0)
            #expect(throws: PackageError.invalidTree) {
                try WallpaperPackage.load(at: root, appVersion: "0.1.0")
            }
        }
        try withPackage { root in
            let json = manifestFixture.replacingOccurrences(of: "cover.png", with: "Cover.png")
            try Data(json.utf8).write(to: root.appendingPathComponent("manifest.json"))
            #expect(throws: PackageError.invalidTree) {
                try WallpaperPackage.load(at: root, appVersion: "0.1.0")
            }
        }
    }

    @Test
    func managedRemovalRejectsHardLinksAndRedirectedAncestors() throws {
        let storage = try temporaryStorage()
        let fm = FileManager.default
        defer { try? fm.removeItem(at: storage.rootURL) }
        let outside = storage.rootURL.appendingPathComponent("original.mov")
        try Data([7]).write(to: outside)
        let video = fixture(path: "Library/legacy.mov")
        let file = try storage.assetURL(for: video)
        try fm.linkItem(at: outside, to: file)
        #expect(throws: WallpaperStorageError.self) { try storage.removeAsset(for: video) }
        try fm.removeItem(at: file)
        try Data([8]).write(to: file)
        let alias = storage.rootURL.appendingPathComponent("alias")
        try fm.createSymbolicLink(at: alias, withDestinationURL: storage.rootURL.deletingLastPathComponent())
        let redirected = WallpaperStorage(rootURL: alias.appendingPathComponent(storage.rootURL.lastPathComponent))
        #expect(throws: WallpaperStorageError.self) { try redirected.removeAsset(for: video) }
        #expect(try Data(contentsOf: file) == Data([8]))
        #expect(try Data(contentsOf: outside) == Data([7]))
    }
}

extension WallpaperStudioTests {
    private func withTransfer(
        _ test: @MainActor (WallpaperPackageTransfer, WallpaperLibrary, URL, URL) async throws -> Void
    ) async throws {
        let fm = FileManager.default
        let parent = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let storage = WallpaperStorage(rootURL: parent.appendingPathComponent("Managed", isDirectory: true))
        try storage.prepareDirectories()
        defer { try? fm.removeItem(at: parent) }
        let source = parent.appendingPathComponent("Lake.wallpaperstudio", isDirectory: true)
        try withPackage { try fm.copyItem(at: $0, to: source) }
        let output = parent.appendingPathComponent("Output", isDirectory: true)
        try fm.createDirectory(at: output, withIntermediateDirectories: false)
        let library = WallpaperLibrary(persistence: .init(metadataURL: storage.metadataURL))
        try await test(WallpaperPackageTransfer(storage: storage, appVersion: "0.1.0"), library, source, output)
    }

    @Test
    func packageRoundTripSurvivesReloadAndRemoval() async throws {
        try await withTransfer { transfer, library, source, output in
            let storage = transfer.storage
            let original = try Data(contentsOf: source.appendingPathComponent("content/loop.mp4"))
            let item = try await library.importPackage(from: source, using: transfer, approveUpdate: { _, _ in false })
            let managed = try storage.assetURL(for: item)
            #expect(try Data(contentsOf: managed) == original)
            try await VideoImportValidator().validate(managed)
            let restored = WallpaperLibrary(persistence: .init(metadataURL: storage.metadataURL))
            restored.load()
            #expect(restored.wallpapers.first?.package == item.package)
            let exported = try await transfer.export(item, to: output)
            let manifest = try WallpaperPackage.load(at: exported, appVersion: "0.1.0")
            #expect(manifest.id == "org.example.lake" && manifest.tags == ["nature"])
            #expect(try Data(contentsOf: exported.appendingPathComponent(manifest.entrypoint)) == original)
            let originalCover = try Data(contentsOf: source.appendingPathComponent("cover.png"))
            #expect(try Data(contentsOf: exported.appendingPathComponent(manifest.preview)) == originalCover)
            try restored.removeFiles(for: restored.remove(wallpaperID: item.id), in: storage)
            #expect(!FileManager.default.fileExists(atPath: managed.path))
            #expect(try Data(contentsOf: source.appendingPathComponent("content/loop.mp4")) == original)
            let again = try await restored.importPackage(from: exported, using: transfer, approveUpdate: { _, _ in false })
            #expect(again.id != item.id && again.package?.contentID == manifest.id)
        }
    }

    @Test
    func legacyVideoExportsWithoutMigrationOrOverwritingDestination() async throws {
        try await withTransfer { transfer, library, _, output in
            let storage = transfer.storage
            let id = UUID()
            let json = """
            {"wallpapers":[{"id":"\(id.uuidString)","title":"Old","assetRelativePath":"Library/Old Movie.mp4"}],
            "assignments":[{"displayID":"desk","wallpaperID":"\(id.uuidString)"}]}
            """
            try Data(json.utf8).write(to: storage.metadataURL)
            library.load()
            let old = try #require(library.wallpaper(withID: id))
            let path = try storage.assetURL(for: old)
            try FileManager.default.copyItem(at: videoFixture(), to: path)
            let before = try Data(contentsOf: storage.metadataURL)
            let exported = try await transfer.export(old, to: output)
            let manifest = try WallpaperPackage.load(at: exported, appVersion: transfer.appVersion)
            #expect(manifest.title == "Old" && manifest.revision == 1)
            #expect(try Data(contentsOf: storage.metadataURL) == before)
            let sentinel = exported.appendingPathComponent("keep.txt")
            try Data([7]).write(to: sentinel)
            do {
                _ = try await transfer.export(old, to: output)
                Issue.record("Overwrote an existing export")
            } catch PackageTransferError.destinationExists {}
            #expect(try Data(contentsOf: sentinel) == Data([7]))
            try FileManager.default.removeItem(at: sentinel)
            let new = try await library.importPackage(from: exported, using: transfer, approveUpdate: { _, _ in false })
            #expect(new.id != id && old.package == nil)
            #expect(library.wallpaper(withID: id) == old && library.assignments.first?.wallpaperID == id)
            let copied = try Data(contentsOf: storage.assetURL(for: new))
            #expect(try Data(contentsOf: path) == copied)
        }
    }

    @Test
    func confirmedUpdatePreservesLocalStateAndRejectsConflicts() async throws {
        try await withTransfer { transfer, library, source, _ in
            let first = try await library.importPackage(from: source, using: transfer, approveUpdate: { _, _ in false })
            let oldURL = try transfer.storage.assetURL(for: first)
            try library.assign(wallpaperID: first.id, to: makeDisplay(id: "a", name: "Desk", x: 0))
            _ = try library.updateScalingMode(.fit, for: first.id)
            let assignments = library.assignments
            let json = source.appendingPathComponent("manifest.json")
            do {
                _ = try await library.importPackage(from: source, using: transfer, approveUpdate: { _, _ in true })
                Issue.record("Accepted the same revision")
            } catch PackageTransferError.duplicate {}
            let newer = manifestFixture.replacingOccurrences(of: "\"revision\": 1", with: "\"revision\": 2")
            try Data(newer.utf8).write(to: json)
            do {
                _ = try await library.importPackage(from: source, using: transfer, approveUpdate: { _, _ in false })
                Issue.record("Ignored a declined update")
            } catch is CancellationError {}
            #expect(FileManager.default.fileExists(atPath: oldURL.path))
            let updated = try await library.importPackage(from: source, using: transfer, approveUpdate: { _, _ in true })
            #expect(updated.id == first.id && updated.createdAt == first.createdAt && updated.scalingMode == .fit)
            #expect(updated.package?.revision == 2 && library.wallpapers.count == 1)
            #expect(!FileManager.default.fileExists(atPath: oldURL.path))
            try Data(manifestFixture.utf8).write(to: json)
            do {
                _ = try await library.importPackage(from: source, using: transfer, approveUpdate: { _, _ in true })
                Issue.record("Accepted an older revision")
            } catch PackageTransferError.older {}
            library.load()
            #expect(library.assignments == assignments && library.wallpaper(withID: first.id)?.package == updated.package)
            #expect(try !library.hasInterruptedPackageTransfer(in: transfer.storage))
        }
    }

    @Test
    func failedPackageMetadataSaveRollsBackOnlyNewInstallation() async throws {
        try await withTransfer { transfer, library, source, _ in
            let storage = transfer.storage
            let old = try await library.importPackage(from: source, using: transfer, approveUpdate: { _, _ in false })
            let saved = try Data(contentsOf: storage.metadataURL)
            let backup = storage.rootURL.appendingPathComponent("saved.json")
            let fm = FileManager.default
            try fm.moveItem(at: storage.metadataURL, to: backup)
            try fm.createSymbolicLink(at: storage.metadataURL, withDestinationURL: backup)
            let newer = manifestFixture.replacingOccurrences(of: "\"revision\": 1", with: "\"revision\": 2")
            try Data(newer.utf8).write(to: source.appendingPathComponent("manifest.json"))
            do {
                _ = try await library.importPackage(from: source, using: transfer, approveUpdate: { _, _ in true })
                Issue.record("Committed to a redirected metadata file")
            } catch WallpaperStorageError.invalidManagedPath {}
            #expect(library.wallpapers == [old])
            #expect(try Data(contentsOf: backup) == saved)
            #expect(try !library.hasInterruptedPackageTransfer(in: storage))
            try await VideoImportValidator().validate(storage.assetURL(for: old))
        }
    }

    @Test
    func packageMediaMustBePlayableEvenWithValidHeader() async throws {
        try await withTransfer { transfer, library, source, _ in
            let file = source.appendingPathComponent("content/loop.mp4")
            let bytes = try Data(contentsOf: file)
            try Data(bytes.prefix(40)).write(to: file)
            _ = try WallpaperPackage.load(at: source, appVersion: transfer.appVersion)
            do {
                _ = try await library.importPackage(from: source, using: transfer, approveUpdate: { _, _ in false })
                Issue.record("Accepted a truncated movie")
            } catch is VideoImportError {}
            #expect(library.wallpapers.isEmpty)
            #expect(try !library.hasInterruptedPackageTransfer(in: transfer.storage))
        }
    }

    @Test
    func cancelledPublishAndExclusiveCollisionPreserveOtherFiles() async throws {
        try await withTransfer { transfer, library, source, _ in
            let manifest = try await transfer.inspect(source)
            let staged = try await transfer.stageImport(source, expected: manifest)
            let parent = transfer.storage.packagesURL
            let existing = parent.appendingPathComponent("existing.wallpaperstudio")
            try FileManager.default.createDirectory(at: existing, withIntermediateDirectories: false)
            #expect(throws: PackageTransferError.destinationExists) { try staged.publish(as: existing.lastPathComponent) }
            let job = Task { @MainActor in try staged.publish(as: "cancelled.wallpaperstudio") }
            job.cancel()
            do {
                _ = try await job.value
                Issue.record("Published after cancellation")
            } catch is CancellationError {}
            try staged.discard()
            #expect(try FileManager.default.contentsOfDirectory(atPath: parent.path) == [existing.lastPathComponent])
            #expect(try library.hasInterruptedPackageTransfer(in: transfer.storage))
            #expect(FileManager.default.fileExists(atPath: existing.path))
        }
    }

    @Test
    func packageTransferRejectsRedirectedStorageAndManagedExports() async throws {
        try await withTransfer { transfer, library, source, output in
            let storage = transfer.storage
            let fm = FileManager.default
            try fm.removeItem(at: storage.packagesURL)
            try fm.createSymbolicLink(at: storage.packagesURL, withDestinationURL: output)
            do {
                _ = try await library.importPackage(from: source, using: transfer, approveUpdate: { _, _ in false })
                Issue.record("Followed a storage link")
            } catch WallpaperStorageError.invalidManagedPath {}
            #expect(try fm.contentsOfDirectory(atPath: output.path).isEmpty)
            do {
                _ = try await transfer.export(fixture(path: "Library/no.mov"), to: storage.libraryURL)
                Issue.record("Exported into managed storage")
            } catch PackageTransferError.invalidDestination {}
            #expect(library.wallpapers.isEmpty)
        }
    }
}

extension WallpaperStudioTests {
    @Test
    func changedStagedPreviewCannotBePublished() async throws {
        try await withTransfer { transfer, library, source, _ in
            let manifest = try await transfer.inspect(source)
            let staged = try await transfer.stageImport(source, expected: manifest)
            let preview = staged.url.appendingPathComponent(staged.manifest.preview)
            try Data([0]).write(to: preview, options: .atomic)
            #expect(throws: PackageTransferError.changed) { try staged.publish(as: "bad.wallpaperstudio") }
            try staged.discard()
            #expect(try !library.hasInterruptedPackageTransfer(in: transfer.storage))
        }
    }
}

// MARK: - Library browsing and local edits

extension WallpaperStudioTests {
    @Test
    func legacyLibraryDefaultsAndMetadataSurviveReload() throws {
        let storage = try temporaryStorage()
        defer { try? FileManager.default.removeItem(at: storage.rootURL) }
        let id = UUID()
        let json = """
        {"wallpapers":[{"id":"\(id)","title":"Old","assetRelativePath":"Library/old.mov"}],
         "assignments":[{"displayID":"screen","wallpaperID":"\(id)"}]}
        """
        try Data(json.utf8).write(to: storage.metadataURL)
        let library = WallpaperLibrary(persistence: .init(metadataURL: storage.metadataURL))
        library.load()
        let original = try #require(library.wallpaper(withID: id))
        #expect(!original.isFavorite && original.tags.isEmpty && original.author == nil)
        #expect(library.state.recentlyApplied.isEmpty)
        let assignments = library.assignments
        try library.toggleFavorite(id)
        try library.edit(id, title: "  River  ")
        try library.recordApplication(id)
        library.load()
        let edited = try #require(library.wallpaper(withID: id))
        #expect(edited.isFavorite && edited.title == "River")
        #expect(edited.hasSameMedia(as: original) && edited.createdAt == original.createdAt)
        #expect(library.assignments == assignments && library.state.recentlyApplied == [id])
        #expect(library.thumbnailRevision == 0)
        let before = library.state
        for invalid in ["   ", "bad\nname", String(repeating: "x", count: 161)] {
            #expect(throws: WallpaperLibraryError.self) { try library.edit(id, title: invalid) }
        }
        #expect(library.state == before)
        library.load()
        #expect(library.state == before)
    }

    @Test
    func favoriteAndRenameRollBackWhenMetadataIsUnwritable() throws {
        let storage = try temporaryStorage()
        defer { try? FileManager.default.removeItem(at: storage.rootURL) }
        let library = WallpaperLibrary(persistence: .init(metadataURL: storage.metadataURL))
        let item = fixture(path: "Library/river.mp4")
        try library.add(item)
        let before = library.state
        let original = storage.rootURL.appendingPathComponent("backup.json")
        try FileManager.default.moveItem(at: storage.metadataURL, to: original)
        try FileManager.default.createSymbolicLink(at: storage.metadataURL, withDestinationURL: original)
        #expect(throws: WallpaperStorageError.self) { try library.toggleFavorite(item.id) }
        #expect(throws: WallpaperStorageError.self) { try library.edit(item.id, title: "Changed") }
        #expect(library.state == before)
        #expect(WallpaperLibraryPersistence(metadataURL: original).load() == before)
    }

    @Test
    func librarySortIsStableWhenTitlesAndDatesCollide() throws {
        let firstID = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000001"))
        let secondID = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000002"))
        var first = fixture(id: firstID, path: "Library/one.mp4")
        var second = fixture(id: secondID, path: "Library/two.mp4")
        first.title = "Lake 2"
        first.isFavorite = true
        second.title = first.title
        let date = Date(timeIntervalSince1970: 200)
        let newer = Wallpaper(id: UUID(), title: "Lake 10", assetRelativePath: "Library/new.mov",
                              originalFilename: "sunset.mov", originalFileExtension: "mov",
                              createdAt: date, updatedAt: date)
        let state = WallpaperLibraryState(wallpapers: [second, newer, first])
        #expect(state.visible(query: "", favoritesOnly: false, sortByName: true) == [first, second, newer])
        #expect(state.visible(query: "", favoritesOnly: false, sortByName: false) == [newer, first, second])
        #expect(state.visible(query: " lake ", favoritesOnly: true, sortByName: true) == [first])
        #expect(state.visible(query: "SUNSET", favoritesOnly: false, sortByName: true) == [newer])
        #expect(state.visible(query: "sunset", favoritesOnly: true, sortByName: false).isEmpty)
    }

    @Test
    func quickChoicesIgnoreEditsAndDropMissingOrRemovedItems() throws {
        let storage = try temporaryStorage()
        defer { try? FileManager.default.removeItem(at: storage.rootURL) }
        let library = WallpaperLibrary(persistence: .init(metadataURL: storage.metadataURL))
        let items = (0..<8).map { fixture(path: "Library/\($0).mov") }
        for item in items {
            try library.add(item)
            try library.recordApplication(item.id)
        }
        try library.recordApplication(items[5].id)
        try library.toggleFavorite(items[0].id)
        try library.edit(items[1].id, title: "Just edited")
        library.load()
        let choices = library.state.quickChoices(excluding: [items[7].id])
        #expect(choices.count == 6)
        #expect(choices.prefix(3).map(\.id) == [items[0].id, items[5].id, items[6].id])
        #expect(!choices.contains { $0.id == items[1].id || $0.id == items[7].id })
        #expect(library.state.recentlyApplied.count == 6)
        try library.remove(wallpaperID: items[5].id)
        library.load()
        #expect(!library.state.recentlyApplied.contains(items[5].id))
    }

    @Test
    func metadataRefreshDoesNotRetryFailedPlaybackOrChangeAnotherDisplay() throws {
        let engine = try isolatedEngine()
        defer { engine.shutdown() }
        let a = makeDisplay(id: "a", name: "Main", x: 0)
        let b = makeDisplay(id: "b", name: "Second", x: 100)
        engine.handleTopologyChange(.compare(previous: [], current: [a, b]))
        var first = fixture(path: "Library/a.mov")
        let second = fixture(path: "Library/b.mov")
        engine.assignWallpaper(first, to: a.id)
        engine.assignWallpaper(second, to: b.id)
        engine.assetsDidDisappear([first.id])
        let errors = engine.playbackErrors
        first.title = "New title"
        first.isFavorite = true
        engine.updateWallpaper(first)
        #expect(engine.wallpaperAssignments[a.id] == first)
        #expect(engine.wallpaperAssignments[b.id] == second)
        #expect(!errors.isEmpty && engine.playbackErrors == errors)
        #expect(!engine.hasSession(for: a.id, wallpaperID: first.id))
    }

    @Test
    func localPackageEditsAreSearchableAndStayOutOfExports() async throws {
        try await withTransfer { transfer, library, source, output in
            let item = try await library.importPackage(from: source, using: transfer, approveUpdate: { _, _ in false })
            #expect(item.author == "Example" && item.tags == ["nature"])
            try library.toggleFavorite(item.id)
            try library.edit(item.id, title: "My Lake", author: "Avery", tags: [" Blue ", "blue", "Calm"])
            library.load()
            for query in ["avery", "CALM", "blue", "org.example.lake", "my lake", "loop.mp4"] {
                let results = library.state.visible(query: query, favoritesOnly: true, sortByName: false)
                #expect(results.map(\.id) == [item.id])
            }
            let current = try #require(library.wallpaper(withID: item.id))
            #expect(current.tags == ["Blue", "Calm"])
            let exported = try await transfer.export(current, to: output)
            let manifest = try WallpaperPackage.load(at: exported, appVersion: transfer.appVersion)
            #expect(manifest.author == "Example" && manifest.title == "Lake" && manifest.tags == ["nature"])
            let newer = manifestFixture.replacingOccurrences(of: "\"revision\": 1", with: "\"revision\": 2")
            try Data(newer.utf8).write(to: source.appendingPathComponent("manifest.json"))
            let updated = try await library.importPackage(from: source, using: transfer, approveUpdate: { _, _ in true })
            #expect(updated.id == item.id && updated.isFavorite && updated.title == "My Lake")
            #expect(updated.author == current.author && updated.tags == current.tags)
            #expect(!updated.hasSameMedia(as: current))
            #expect(transfer.storage.thumbnailURL(for: updated) != transfer.storage.thumbnailURL(for: current))
        }
    }

    @Test
    func oldPackageReceiptsRecoverCreditsWithoutRewritingTheIndex() async throws {
        try await withTransfer { transfer, library, source, _ in
            let item = try await library.importPackage(from: source, using: transfer, approveUpdate: { _, _ in false })
            let url = transfer.storage.metadataURL
            let initial = try Data(contentsOf: url)
            var json = try #require(JSONSerialization.jsonObject(with: initial) as? [String: Any])
            var entries = try #require(json["wallpapers"] as? [[String: Any]])
            for key in ["author", "tags", "isFavorite", "localEdits"] { entries[0].removeValue(forKey: key) }
            json["wallpapers"] = entries
            let old = try JSONSerialization.data(withJSONObject: json)
            try old.write(to: url)
            library.load()
            #expect(library.wallpaper(withID: item.id)?.author == nil)
            await library.loadMissingCredits(using: transfer)
            #expect(library.wallpaper(withID: item.id)?.author == "Example")
            #expect(library.wallpaper(withID: item.id)?.tags == ["nature"])
            #expect(try Data(contentsOf: url) == old)
        }
    }

    @Test
    func duplicateMoviesOwnTheirFilesAndNeverInheritAssignments() async throws {
        try await withTransfer { transfer, library, _, output in
            let storage = transfer.storage
            let source = output.appendingPathComponent("Lake.mp4")
            try FileManager.default.copyItem(at: videoFixture(), to: source)
            let original = try await library.importMovie(from: source, in: storage)
            let path = try storage.assetURL(for: original)
            try library.assign(wallpaperID: original.id, to: makeDisplay(id: "a", name: "Desk", x: 0))
            try library.toggleFavorite(original.id)
            let copy = try await library.importMovie(from: path, in: storage, duplicating: original)
            let next = try await library.importMovie(from: path, in: storage, duplicating: original)
            #expect(copy.title == "Lake Copy" && next.title == "Lake Copy 2")
            #expect(copy.id != original.id && !copy.isFavorite && copy.assetRelativePath != original.assetRelativePath)
            #expect(library.assignments.map(\.wallpaperID) == [original.id])
            let bytes = try Data(contentsOf: source)
            try library.removeFiles(for: library.remove(wallpaperID: copy.id), in: storage)
            #expect(try Data(contentsOf: path) == bytes)
            try library.removeFiles(for: library.remove(wallpaperID: original.id), in: storage)
            #expect(try Data(contentsOf: storage.assetURL(for: next)) == bytes)
            #expect(try Data(contentsOf: source) == bytes)
            #expect(library.assignments.isEmpty)
        }
    }

    @Test
    func batchSkipsLinksAndRepeatedURLsAndContinuesAfterErrors() async throws {
        try await withTransfer { transfer, library, package, folder in
            let movie = folder.appendingPathComponent("clip.mp4")
            let invalid = folder.appendingPathComponent("broken.mp4")
            let link = folder.appendingPathComponent("link.mp4")
            try FileManager.default.copyItem(at: videoFixture(), to: movie)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: movie)
            try Data([1]).write(to: invalid)
            let remote = try #require(URL(string: "https://example.invalid/movie.mp4"))
            let report = try await WallpaperImport.run([remote, link, invalid, movie, movie, folder, package], progress: { _ in }) {
                url, kind in
                switch kind {
                case .image: _ = try await library.importImage(from: url, in: transfer.storage)
                case .movie: _ = try await library.importMovie(from: url, in: transfer.storage)
                case .package:
                    _ = try await library.importPackage(from: url, using: transfer, approveUpdate: { _, _ in false })
                }
            }
            #expect(report.completed == 2 && report.rows.count == 7)
            #expect(report.rows[4].outcome == .skipped("Already selected"))
            #expect(library.wallpapers.count == 2 && library.assignments.isEmpty)
            let files = try FileManager.default.contentsOfDirectory(atPath: transfer.storage.libraryURL.path)
            #expect(files.count == 1)
        }
    }

    @Test
    func importLimitAndCancellationLeaveUnstartedItemsAlone() async throws {
        let movie = try videoFixture()
        do {
            _ = try await WallpaperImport.run(Array(repeating: movie, count: WallpaperImport.limit + 1),
                                             progress: { _ in }) { _, _ in Issue.record("Started oversized import") }
            Issue.record("Accepted an oversized batch")
        } catch WallpaperImportError.tooMany {}
        let job = Task { @MainActor in
            try await WallpaperImport.run([movie, movie], progress: { _ in }) { _, _ in
                Issue.record("Started a cancelled import")
            }
        }
        job.cancel()
        let report = try await job.value
        #expect(report.rows.map(\.outcome) == [.cancelled, .cancelled])
    }

    @Test
    func cacheRevisionReadsReplacementAtTheSameURL() async throws {
        try await withTransfer { transfer, _, package, _ in
            let cache = ThumbnailCache()
            let url = try transfer.storage.writableThumbnailURL(for: UUID())
            try await VideoThumbnailGenerator().generate(from: videoFixture(), to: url)
            let before = await cache.image(at: url, revision: 0)
            try Data(contentsOf: package.appendingPathComponent("cover.png")).write(to: url, options: .atomic)
            let after = await cache.image(at: url, revision: 1)
            #expect(before != nil && after != nil)
            #expect(before?.width != after?.width)
        }
    }
}

extension WallpaperStudioTests {
    @Test
    func sceneRevisionKeepsLocalIdentityDisplayOverridesAndUserEdits() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let storage = WallpaperStorage(rootURL: root.appendingPathComponent("managed"))
        try storage.prepareDirectories()
        defer { try? FileManager.default.removeItem(at: root) }
        let library = WallpaperLibrary(persistence: .init(metadataURL: storage.metadataURL))
        let transfer = WallpaperPackageTransfer(storage: storage, appVersion: "0.1.0")
        let original = try library.addAurora()
        var local = original.auroraSettings
        local.speed = 2
        let edited = try library.updateAurora(local, for: original.id)
        let package = try await transfer.export(edited, to: root)
        let installed = try await library.importPackage(from: package, using: transfer, approveUpdate: { _, _ in false })
        #expect(installed.id != original.id && installed.packageDefaults == local && installed.auroraOverride == nil)

        let display = makeDisplay(id: "external", name: "Test", x: 100)
        try library.assign(wallpaperID: installed.id, to: display)
        _ = try library.toggleFavorite(installed.id)
        _ = try library.edit(installed.id, title: "My night sky")
        var override = local
        override.intensity = 0.5
        _ = try library.updateAurora(override, for: installed.id)
        try library.updateAuroraOverride(.defaults, wallpaperID: installed.id, displayID: display.id)

        let manifestURL = package.appendingPathComponent("manifest.json")
        let second = makeDisplay(id: "built-in", name: "Internal", x: 0)
        try library.assign(wallpaperID: original.id, to: second)
        #expect(Set(library.assignments.map(\.wallpaperID)) == Set([original.id, installed.id]))
        var json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as? [String: Any])
        json["revision"] = 2
        json["title"] = "Publisher update"
        json["aurora"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(AuroraSettings.defaults))
        let updated = try JSONSerialization.data(withJSONObject: json)
        try updated.write(to: manifestURL, options: .atomic)
        let next = try await library.importPackage(from: package, using: transfer, approveUpdate: { _, _ in true })
        #expect(next.id == installed.id && next.isFavorite && next.title == "My night sky")
        #expect(next.packageDefaults == .defaults && next.auroraSettings == override)
        library.load()
        #expect(library.assignments.first?.auroraOverride == .defaults)
        #expect(library.wallpaper(withID: original.id)?.auroraSettings == local)
        let reset = try library.updateAurora(next.packageDefaults, for: next.id)
        #expect(reset.auroraOverride == nil)
        try library.updateAuroraOverride(nil, wallpaperID: reset.id, displayID: display.id)
        #expect(library.assignments.first?.auroraOverride == nil)

        json["revision"] = 3
        try JSONSerialization.data(withJSONObject: json).write(to: manifestURL, options: .atomic)
        await #expect(throws: PackageTransferError.changed) {
            try await library.importPackage(from: package, using: transfer, approveUpdate: { _, _ in
                // Simulate replacing the reviewed manifest before the second read.
                do { try updated.write(to: manifestURL, options: .atomic) }
                catch { Issue.record("Unable to replace test manifest") }
                return true
            })
        }
        #expect(library.wallpaper(withID: next.id)?.scenePackage?.revision == 2)
        try Data([1]).write(to: package.appendingPathComponent("extra.bin"))
        #expect(throws: PackageValidationError.self) { try WallpaperPackage.load(at: package, appVersion: "0.1.0") }
    }

    @Test
    func singleImageImportOwnsACopyAndRollsBackFailedDecode() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let storage = WallpaperStorage(rootURL: root.appendingPathComponent("managed"))
        try storage.prepareDirectories()
        defer { try? FileManager.default.removeItem(at: root) }
        let library = WallpaperLibrary(persistence: .init(metadataURL: storage.metadataURL))
        let url = root.appendingPathComponent("tiny.png")
        // The same 2 × 2 grayscale fixture used by the schema-1 package tests.
        let bytes = try #require(Data(base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAAAAABX3VL4AAAADklEQVR4nGNgYGBgYAAAAAYAAXKCmeoAAAAASUVORK5CYII="))
        try bytes.write(to: url)
        let item = try await library.importImage(from: url, in: storage)
        #expect(item.type == .image)
        #expect(try Data(contentsOf: storage.assetURL(for: item)) == bytes)
        let transfer = WallpaperPackageTransfer(storage: storage, appVersion: "0.1.0")
        let exported = try await transfer.export(item, to: root)
        let installed = try await library.importPackage(from: exported, using: transfer, approveUpdate: { _, _ in false })
        #expect(installed.type == .image && installed.package != nil)
        #expect(try Data(contentsOf: storage.assetURL(for: installed)) == bytes)
        let thumbnail = storage.thumbnailURL(for: item.id)
        #expect(try Data(contentsOf: thumbnail).starts(with: [0xff, 0xd8]))
        try Data([0, 1, 2]).write(to: url)
        await #expect(throws: StillImageError.self) { try await library.importImage(from: url, in: storage) }
        #expect(try LocalDirectory.open(storage.libraryURL).names(limit: 1).count == 1)
        try library.removeFiles(for: library.remove(wallpaperID: item.id), in: storage)
        #expect(try Data(contentsOf: url) == Data([0, 1, 2]))
        #expect(!FileManager.default.fileExists(atPath: thumbnail.path))
    }

    @Test
    func newerLibraryCannotBeOverwrittenByAddingContent() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let storage = WallpaperStorage(rootURL: root)
        try storage.prepareDirectories()
        defer { try? FileManager.default.removeItem(at: root) }
        let bytes = Data(#"{"schemaVersion":99,"wallpapers":[{"type":"future"}]}"#.utf8)
        try bytes.write(to: storage.metadataURL)
        let library = WallpaperLibrary(persistence: .init(metadataURL: storage.metadataURL))
        library.load()
        #expect(throws: WallpaperLibraryError.self) { try library.addAurora() }
        #expect(try Data(contentsOf: storage.metadataURL) == bytes)
    }

    @Test
    func appearanceBoundsAndClockContinuity() {
        var settings = AuroraSettings.defaults
        settings.speed = .infinity
        #expect(!settings.isValid)
        settings = .defaults
        settings.intensity = .nan
        #expect(!settings.isValid)
        var clock = AuroraClock()
        clock.setRunning(true, at: 0)
        let before = clock.phase(at: 5)
        clock.setSpeed(2, at: 5)
        #expect(clock.phase(at: 5) == before)
        clock.setRunning(false, at: 6)
        #expect(clock.phase(at: 60) == clock.phase(at: 6))
        var video = VideoAppearance()
        video.loop = .init(start: 2, end: 1)
        #expect(!video.isValid)
        video.loop = nil
        video.zoom = .infinity
        #expect(!video.isValid)
    }
}

extension WallpaperStudioTests {
    @Test
    func sceneRejectsOutOfRangeAndOffStepProperties() throws {
        var scene = WallpaperPackage(schemaVersion: 2, id: "studio.example.aurora", revision: 1,
            title: "Fixture", author: "Test", type: "aurora", entrypoint: "", preview: "",
            tags: nil, minimumAppVersion: "0.1.0", aurora: .defaults)
        for speed in [0.0, 0.3, 3.25] {
            scene.aurora?.speed = speed
            let data = try JSONEncoder().encode(scene)
            #expect(throws: PackageValidationError.invalidManifest) {
                try WallpaperPackage.validate(data, appVersion: "0.1.0")
            }
        }
        scene.aurora = .defaults
        scene.entrypoint = "../another-file"
        #expect(throws: PackageValidationError.invalidManifest) {
            try WallpaperPackage.validate(JSONEncoder().encode(scene), appVersion: "0.1.0")
        }
    }

    @Test
    func oversizedImageIsRejectedBeforeCopy() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let storage = WallpaperStorage(rootURL: root.appendingPathComponent("managed"))
        try storage.prepareDirectories()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("oversized.png")
        try Data([0]).write(to: url)
        let file = try FileHandle(forWritingTo: url)
        try file.truncate(atOffset: UInt64(StillImageDecoder.byteLimit) + 1)
        try file.close()
        await #expect(throws: StillImageError.self) { try await WallpaperImport.kind(of: url) }
        #expect(try LocalDirectory.open(storage.libraryURL).names(limit: 0).isEmpty)
    }
}

extension WallpaperStudioTests {
    @Test
    func webFolderTransferPreservesVirtualNamesAndNeverExecutesAnImportedPage() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let storage = WallpaperStorage(rootURL: root.appendingPathComponent("managed"))
        try storage.prepareDirectories()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("copy.wallpaperstudio")
        try FileManager.default.copyItem(at: #require(WebContent.demoURL), to: source)
        let library = WallpaperLibrary(persistence: .init(metadataURL: storage.metadataURL))
        let transfer = WallpaperPackageTransfer(storage: storage, appVersion: "0.1.0")
        let item = try await library.importPackage(from: source, using: transfer, approveUpdate: { _, _ in false })
        #expect(item.bundledWebDemo == false)
        let cover = try #require(storage.thumbnailURL(for: item))
        #expect(try WallpaperSource(item, assetURL: storage.assetURL(for:)) == .image(cover))
        let exported = try await transfer.export(item, to: root)
        let manifest = try await transfer.inspect(exported)
        let script = try #require(manifest.web?.assets["art/tide.js"])
        #expect(try Data(contentsOf: exported.appendingPathComponent(script)) ==
                Data(contentsOf: source.appendingPathComponent("art/tide.js")))
        let builtin = try await library.importPackage(from: #require(WebContent.demoURL), using: transfer,
                                                      approveUpdate: { _, _ in false })
        #expect(builtin.id != item.id && builtin.bundledWebDemo == true)
        #expect(try WallpaperSource(builtin, assetURL: storage.assetURL(for:)) == .bundledWebDemo)
        try library.removeFiles(for: library.remove(wallpaperID: builtin.id), in: storage)
        try library.removeFiles(for: library.remove(wallpaperID: item.id), in: storage)
        #expect(try LocalDirectory.open(storage.packagesURL).names(limit: 0).isEmpty)
        #expect(FileManager.default.fileExists(atPath: source.path))
    }

    @Test
    func webImportRejectsLinksExtraFilesAndOversizedAssetsBeforeCommit() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let storage = WallpaperStorage(rootURL: root.appendingPathComponent("managed"))
        try storage.prepareDirectories()
        defer { try? FileManager.default.removeItem(at: root) }
        let fm = FileManager.default
        let transfer = WallpaperPackageTransfer(storage: storage, appVersion: "0.1.0")
        let library = WallpaperLibrary(persistence: .init(metadataURL: storage.metadataURL))
        let bundled = try #require(WebContent.demoURL)
        for kind in ["link", "hardlink", "extra", "oversize"] {
            let folder = root.appendingPathComponent(kind + ".wallpaperstudio")
            try fm.copyItem(at: bundled, to: folder)
            let script = folder.appendingPathComponent("art/tide.js")
            switch kind {
            case "link", "hardlink":
                try fm.removeItem(at: script)
                let target = bundled.appendingPathComponent("art/tide.js")
                if kind == "link" { try fm.createSymbolicLink(at: script, withDestinationURL: target) }
                else {
                    let external = root.appendingPathComponent("outside.js")
                    try Data("void 0".utf8).write(to: external)
                    try fm.linkItem(at: external, to: script)
                }
            case "extra": try Data([1]).write(to: folder.appendingPathComponent("extra.bin"))
            default:
                let file = try FileHandle(forWritingTo: script)
                try file.truncate(atOffset: UInt64(WebContent.assetBytes + 1))
                try file.close()
            }
            await #expect(throws: PackageTransferError.invalidPackage) {
                try await library.importPackage(from: folder, using: transfer, approveUpdate: { _, _ in true })
            }
            #expect(library.wallpapers.isEmpty)
            #expect(try LocalDirectory.open(storage.packagesURL).names(limit: 0).isEmpty)
        }
    }

    @Test
    func webResourceNamesAndRangesAreBounded() throws {
        for name in ["../asset.js", "/asset.js", "art/%2e%2e/a.js", "art//a.js", "Art/a.js",
                     "art/a.js?x=1", "art/a.js#fragment", "a/b/c/d/e.js", "art/a\\b.js"] {
            #expect(!WebContent.validName(name))
        }
        let resources = try WebResources()
        let url = try #require(URL(string: "ws-local://demo/art/tide.js"))
        var request = URLRequest(url: url)
        let (_, full) = try resources.response(for: request)
        request.setValue("bytes=2-6", forHTTPHeaderField: "Range")
        let (response, slice) = try resources.response(for: request)
        #expect(response.statusCode == 206 && slice == full.subdata(in: 2..<7))
        request.httpMethod = "HEAD"
        #expect(try resources.response(for: request).1.isEmpty)
        for invalid in ["bytes=20-1", "bytes=8-9,12-13", "bytes=-0", "bytes=9999999999999999999999-"] {
            request.setValue(invalid, forHTTPHeaderField: "Range")
            #expect(try resources.response(for: request).0.statusCode == 416)
        }
        for address in ["https://example.invalid/", "file:///tmp/index.html", "ws-local://other/art/tide.js",
                        "ws-local://demo/art/tide.js?x=1"] {
            let bad = try #require(URL(string: address))
            #expect(throws: URLError.self) { try resources.response(for: URLRequest(url: bad)) }
        }
    }
}

extension WallpaperStudioTests {
    @Test func work03GalleryFiltersOneThousandEntries() throws {
        let date = Date(timeIntervalSince1970: 0)
        let entries = (0..<1000).map { index in
            var item = Wallpaper(id: UUID(), title: "Scene \(index)", assetRelativePath: "",
                                 originalFilename: "", originalFileExtension: "", type: .image,
                                 createdAt: date, updatedAt: date)
            item.isFavorite = index.isMultiple(of: 2)
            item.mediaFacts = index.isMultiple(of: 3) ? .init(width: 3840, height: 2160, bytes: 100) : nil
            return item
        }
        var state = WallpaperLibraryState(wallpapers: entries)
        state.recentlyApplied = [entries[6].id, entries[0].id]
        let group = WallpaperCollection(id: UUID(), name: "Desk", members: Set(state.recentlyApplied))
        state.collections = [group]
        func result(_ section: LibrarySection) -> [UUID] {
            state.items(in: section, query: "Scene", type: .image, aspect: .landscape,
                        minimumLongEdge: 3840, sortByName: false).map(\.id)
        }
        #expect(result(.favorites).count == 167)
        #expect(result(.recent) == state.recentlyApplied)
        #expect(Set(result(.collection(group.id))) == group.members)
        #expect(result(.all) == result(.all).sorted { $0.uuidString < $1.uuidString })
        #expect(result(.starters).isEmpty)
    }

    @Test func work03SpanUsesDesktopCoordinates() throws {
        let left = makeDisplay(id: "left", name: "Portrait", x: -900, y: -180, width: 900,
                               height: 1600, backingScaleFactor: 1)
        let right = makeDisplay(id: "right", name: "Main", x: 0, width: 1440, height: 900)
        let upper = makeDisplay(id: "upper", name: "Upper", x: 0, y: 900, width: 1200, height: 800)
        let map = try #require(SpanGeometry.viewports([right, upper, left]))
        #expect(map[left.id] == CGRect(x: 0, y: 0, width: 2340, height: 1880))
        #expect(map[right.id] == CGRect(x: -900, y: -180, width: 2340, height: 1880))
        #expect(SpanGeometry.viewports([right]) == nil)
        #expect(SpanGeometry.viewports([right, right]) == nil)
        let mirror = DisplayDescriptor(id: left.id, name: "Mirror", logicalFrame: left.logicalFrame, mirrored: true)
        #expect(SpanGeometry.viewports([right, mirror]) == nil)
        #expect(SpanGeometry.viewports([right, makeDisplay(id: "overlap", name: "Overlap", x: 20)]) == nil)
    }

    @MainActor @Test func work03LegacyProfileAndBatchTransactions() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let index = folder.appendingPathComponent("Library.json")
        let persistence = WallpaperLibraryPersistence(metadataURL: index)
        let library = WallpaperLibrary(persistence: persistence)
        let first = try library.addAurora()
        let second = try library.addAurora()
        let display = makeDisplay(id: "desk", name: "Desk", x: 0)
        try library.assign(wallpaperID: first.id, to: display)
        var object = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: index)) as? [String: Any])
        object["schemaVersion"] = 4
        object.removeValue(forKey: "collections")
        object.removeValue(forKey: "displayProfiles")
        try JSONSerialization.data(withJSONObject: object).write(to: index)
        library.load()
        #expect(library.assignments.first?.wallpaperID == first.id)
        #expect(library.assignments.first?.span == nil)
        #expect(library.wallpapers.count == 2)
        let ids: Set<UUID> = [first.id, second.id]
        let group = try library.createCollection("Work", members: ids)
        try library.saveProfile("Desk")
        let profile = try #require(library.state.displayProfiles.first)
        try library.saveProfile("Office", renaming: profile.id)
        try library.batchEdit(ids, edit: .favorite(true))
        let before = library.state
        #expect(throws: (any Error).self) { try library.batchEdit(ids, edit: .tag("")) }
        #expect(library.state == before)
        _ = try library.remove([first.id])
        library.load()
        #expect(library.state.displayProfiles.first?.assignments.isEmpty == true)
        #expect(library.state.collections.first(where: { $0.id == group })?.members == [second.id])
    }
}

extension WallpaperStudioTests {
    @Test func work03StorageFindsIdenticalBytesAcrossNames() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let storage = WallpaperStorage(rootURL: root)
        try storage.prepareDirectories()
        defer { try? FileManager.default.removeItem(at: root) }
        var items: [Wallpaper] = []
        for (i, bytes) in [Data([1, 2]), Data([1, 2]), Data([2, 1])].enumerated() {
            let filename = "sample\(i).mov"
            try bytes.write(to: storage.libraryURL.appendingPathComponent(filename))
            items.append(Wallpaper(id: UUID(), title: filename, assetRelativePath: "Library/\(filename)",
                                   originalFilename: filename, originalFileExtension: "mov",
                                   createdAt: Date(), updatedAt: Date()))
        }
        let report = try await MediaInspector.shared.inspect(items, storage: storage)
        #expect(report.bytes == 6)
        #expect(report.unreadable == 0)
        #expect(report.duplicateGroups.count == 1)
        #expect(Set(report.duplicateGroups[0].map(\.id)) == Set(items.prefix(2).map(\.id)))
    }

    @MainActor @Test func work03LayoutFailureKeepsPersistenceAndEngineState() throws {
        let engine = WallpaperEngine(wallpaperStorage: WallpaperStorage())
        let before = engine.state
        var attempts = 0
        #expect(throws: LibraryActionError.self) {
            try engine.applyLayout([:], viewports: [:]) {
                attempts += 1
                throw LibraryActionError.stale
            }
        }
        #expect(attempts == 1)
        #expect(engine.state == before)
        #expect(engine.wallpaperAssignments.isEmpty)
    }
}

extension WallpaperStudioTests {
    @Test func rotationsReadLiveCollectionAndFavoritesAndSkipMissingMedia() throws {
        let storage = try temporaryStorage()
        defer { try? FileManager.default.removeItem(at: storage.rootURL) }
        let library = WallpaperLibrary(persistence: .init(metadataURL: storage.metadataURL))
        let a = try library.addAurora()
        let b = try library.addAurora()
        try library.toggleFavorite(b.id)
        let group = try library.createCollection("Morning", members: [a.id, b.id])
        let favorites = WallpaperRotation(source: .favorites)
        let collection = WallpaperRotation(source: .collection(group))
        #expect(favorites.candidates(in: library.state, excluding: []) == [b.id])
        #expect(collection.candidates(in: library.state, excluding: [a.id]) == [b.id])
        try library.batchEdit([b.id], edit: .membership(group, false))
        #expect(collection.candidates(in: library.state, excluding: []) == [a.id])
        #expect(WallpaperRotation(source: .collection(UUID())).candidates(in: library.state, excluding: []).isEmpty)
    }

    @Test func rotationOrderWrapsAndShuffleVisitsEachWallpaperBeforeRepeating() {
        var cursor = RotationCursor()
        let items = [UUID(), UUID(), UUID(), UUID()]
        #expect(cursor.next(among: [], after: nil, shuffle: true) == nil)
        #expect(cursor.next(among: items, after: UUID(), shuffle: false) == items[0])
        #expect(cursor.next(among: items, after: items.last, shuffle: false) == items[0])
        var current: UUID? = items[0]
        var played = [items[0]]
        for _ in 1..<items.count {
            current = cursor.next(among: items, after: current, shuffle: true)
            if let current { played.append(current) }
        }
        #expect(Set(played) == Set(items))
        #expect(cursor.next(among: items, after: current, shuffle: true) != current)
        #expect(cursor.next(among: [items[1]], after: items[1], shuffle: true) == items[1])
    }

    @Test func editingAndDeletingCollectionPreservesMediaAndStopsOnlyDependentRotations() throws {
        let storage = try temporaryStorage()
        defer { try? FileManager.default.removeItem(at: storage.rootURL) }
        let library = WallpaperLibrary(persistence: .init(metadataURL: storage.metadataURL))
        let item = try library.addAurora()
        let id = try library.createCollection("Morning", members: [])
        let original = try #require(library.state.collections.first)
        try library.updateCollection(original, title: "Desk", members: [item.id])
        #expect(throws: LibraryActionError.self) { try library.updateCollection(original, title: "Stale", members: []) }
        var state = library.state
        var a = WallpaperDisplayAssignment(displayIdentity: .init(persistentID: "a"), wallpaperID: item.id)
        var b = WallpaperDisplayAssignment(displayIdentity: .init(persistentID: "b"), wallpaperID: item.id)
        a.rotation = .init(source: .collection(id), interval: .hour, shuffle: true)
        b.rotation = .init(source: .favorites)
        state.assignments = [a, b]
        state.previousLayout = [a]
        state.displayProfiles = [.init(id: UUID(), name: "Work", assignments: [a, b])]
        try library.commit(state)
        library.load()
        #expect(library.assignments == [a, b])
        #expect(library.state.displayProfiles == state.displayProfiles)
        try library.deleteCollection(id)
        library.load()
        #expect(library.wallpapers.map(\.id) == [item.id])
        #expect(library.assignments.map(\.rotation) == [nil, b.rotation])
        #expect(library.state.displayProfiles.first?.assignments.map(\.rotation) == [nil, b.rotation])
        #expect(library.state.previousLayout?.first?.rotation == nil)
    }

    @Test func schemaFiveRotationMigrationPreservesScalingAndMedia() throws {
        let storage = try temporaryStorage()
        defer { try? FileManager.default.removeItem(at: storage.rootURL) }
        let item = fixture(path: "Library/video.mov")
        var assignment = WallpaperDisplayAssignment(displayIdentity: .init(persistentID: "old"), wallpaperID: item.id)
        assignment.scalingOverride = .fit
        let old = WallpaperLibraryState(schemaVersion: 5, wallpapers: [item], assignments: [assignment])
        let persistence = WallpaperLibraryPersistence(metadataURL: storage.metadataURL)
        try persistence.save(old)
        let migrated = persistence.load()
        #expect(migrated.schemaVersion == WallpaperLibraryState.currentSchemaVersion)
        #expect(migrated.wallpapers == [item])
        #expect(migrated.assignments == [assignment])
        #expect(migrated.assignments[0].rotation == nil)
        #expect(migrated == persistence.load())
    }

    @Test func playbackRulesCombineWithThermalPressureAndAccessibility() {
        var inputs = SystemState()
        func policy(app: Bool = false, motion: Bool = true) -> PerformancePolicy {
            .evaluate(system: inputs, profile: .init(), globalPlaybackEnabled: true,
                      displayPaused: false, pauseForApp: app, respectReduceMotion: motion)
        }
        inputs.thermal = .serious
        #expect(policy() == .reduced(.fps15))
        #expect(policy(app: true) == .paused)
        inputs.thermal = .critical
        #expect(policy() == .paused)
        inputs.thermal = .normal
        inputs.reduceMotion = true
        #expect(policy() == .paused)
        #expect(policy(motion: false) == .active(.source))
        inputs.screensAsleep = true
        #expect(policy(motion: false) == .paused)
    }

    @Test func playbackRulesAndDesktopPreferencesSurviveRestart() throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let engine = WallpaperEngine(defaults: defaults)
        engine.setPausedApp("example.app", name: "Example")
        engine.setRespectReduceMotion(false)
        engine.setShowClock(true)
        let restored = WallpaperEngine(defaults: defaults)
        #expect(restored.pausedApps == ["example.app": "Example"])
        #expect(!restored.respectReduceMotion && restored.showClock)
        restored.setPausedApp("example.app", name: nil)
        #expect(WallpaperEngine(defaults: defaults).pausedApps.isEmpty)
    }

    @Test func rotationSuspensionAndDisconnectCancelOnlyAffectedDeadlines() throws {
        let storage = try temporaryStorage()
        defer { try? FileManager.default.removeItem(at: storage.rootURL) }
        let library = WallpaperLibrary(persistence: .init(metadataURL: storage.metadataURL))
        let engine = try isolatedEngine()
        let controller = WallpaperRotationController(engine: engine, library: library)
        defer { controller.stop(); engine.shutdown() }
        let a = makeDisplay(id: "a", name: "A", x: 0)
        let b = makeDisplay(id: "b", name: "B", x: 100)
        let wallpaper = try library.addAurora()
        engine.handleTopologyChange(.compare(previous: [], current: [a, b]))
        var state = library.state
        for display in [a, b] {
            var assignment = WallpaperDisplayAssignment(displayIdentity: .init(display: display), wallpaperID: wallpaper.id)
            assignment.rotation = .init()
            state.assignments.append(assignment)
            engine.assignWallpaper(wallpaper, to: display.id)
        }
        try library.commit(state)
        controller.start()
        let deadline = try #require(controller.nextChange[b.id])
        engine.pauseDisplay(a.id)
        #expect(controller.nextChange[a.id] == nil)
        #expect(controller.nextChange[b.id] == deadline)
        #expect(throws: RotationError.self) { try controller.advance(a.id) }
        engine.resumeDisplay(a.id)
        #expect(controller.nextChange[a.id] != nil)
        engine.handleTopologyChange(.compare(previous: [a, b], current: [b]))
        controller.refresh()
        #expect(controller.nextChange == [b.id: deadline])
        // A synthetic display has no live NSScreen. Failed preparation must preserve its assignment.
        let before = library.state
        #expect(throws: LibraryActionError.self) { try controller.configure(.init(interval: .hour), on: b.id) }
        #expect(library.state == before)
        try controller.configure(nil, on: b.id)
        #expect(controller.nextChange.isEmpty)
        #expect(library.assignments.first { $0.displayIdentity.persistentID == a.id.rawValue }?.rotation != nil)
    }
}

private actor RotationTestClock {
    typealias Interval = WallpaperRotation.Interval
    private var sleepers: [Interval: CheckedContinuation<Void, Never>] = [:]
    private var observers: [Interval: CheckedContinuation<Void, Never>] = [:]

    func sleep(_ interval: Interval) async {
        await withCheckedContinuation { continuation in
            sleepers[interval] = continuation
            observers.removeValue(forKey: interval)?.resume()
        }
    }

    func waitUntilScheduled(_ interval: Interval) async {
        guard sleepers[interval] == nil else { return }
        await withCheckedContinuation { observers[interval] = $0 }
    }

    func fire(_ interval: Interval) { sleepers.removeValue(forKey: interval)?.resume() }
}

extension WallpaperStudioTests {
    @Test(.timeLimit(.minutes(1))) func scheduledRotationRejectsCancelledTicksAndRepeatsForOtherDisplay() async {
        let clock = RotationTestClock()
        let scheduler = RotationScheduler { interval in await clock.sleep(interval) }
        let a = DisplayID(rawValue: "one")
        let b = DisplayID(rawValue: "two")
        let short = WallpaperRotation(interval: .minute)
        let long = WallpaperRotation(interval: .hour)
        var fired: [DisplayID] = []
        scheduler.advance = { fired.append($0) }
        scheduler.reconcile([a: short, b: long])
        await clock.waitUntilScheduled(.minute)
        await clock.waitUntilScheduled(.hour)
        scheduler.reconcile([b: long])
        await clock.fire(.minute)
        await clock.fire(.hour)
        await clock.waitUntilScheduled(.hour)
        #expect(fired == [b])
        scheduler.reconcile([:])
        await clock.fire(.hour)
    }
}

extension WallpaperStudioTests {
    @Test(.enabled(if: !NSScreen.screens.isEmpty)) func rotationInstallsNativeSessionsAndSavesTheCurrentWallpaper() throws {
        let storage = try temporaryStorage()
        defer { try? FileManager.default.removeItem(at: storage.rootURL) }
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        let library = WallpaperLibrary(persistence: .init(metadataURL: storage.metadataURL))
        // Construct real desktop windows and renderers while keeping them offscreen.
        var presented = 0
        let engine = WallpaperEngine(wallpaperStorage: storage, defaults: defaults, showSession: { _ in presented += 1 })
        let controller = WallpaperRotationController(engine: engine, library: library)
        engine.startDisplayMonitoring()
        engine.setRespectReduceMotion(false)
        defer { controller.stop(); engine.shutdown() }
        let display = try #require(engine.displays.first)
        let a = try library.addAurora()
        let b = try library.addAurora()
        controller.start()
        try controller.configure(.init(interval: .hour), on: display.id)
        #expect(engine.hasSession(for: display.id, wallpaperID: a.id))
        try controller.advance(display.id)
        #expect(engine.hasSession(for: display.id, wallpaperID: b.id))
        #expect(presented == 2)
        library.load()
        #expect(library.assignments.first?.wallpaperID == b.id)
        #expect(library.assignments.first?.rotation?.interval == .hour)
        try controller.configure(nil, on: display.id)
        #expect(controller.nextChange.isEmpty)
        #expect(engine.hasSession(for: display.id, wallpaperID: b.id))
        #expect(presented == 2)
    }
}

extension WallpaperStudioTests {
    @Test(.enabled(if: !NSScreen.screens.isEmpty)) func shortcutsResolveEntitiesAndExecuteAgainstTheLiveLibrary() async throws {
        let storage = try temporaryStorage()
        defer { try? FileManager.default.removeItem(at: storage.rootURL) }
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        let engine = WallpaperEngine(wallpaperStorage: storage, defaults: defaults, showSession: { _ in })
        let app = AppDelegate(storage: storage, engine: engine)
        let library = app.wallpaperLibrary
        engine.startDisplayMonitoring()
        engine.setRespectReduceMotion(false)
        app.rotation.start()
        defer { app.rotation.stop(); engine.shutdown() }
        let first = try library.addAurora()
        let second = try library.addAurora()
        StudioAutomation.shared.attach(app)
        let displays = try await DisplayChoiceQuery().suggestedEntities()
        let display = try #require(displays.first)
        let id = DisplayID(rawValue: display.id)
        let choices = try await WallpaperChoiceQuery().entities(for: [second.id, UUID(), first.id])
        #expect(choices.map(\.id) == [second.id, first.id])
        let set = SetStudioWallpaper()
        set.display = display
        set.wallpaper = choices[0]
        _ = try await set.perform()
        #expect(engine.hasSession(for: id, wallpaperID: second.id))
        try library.saveProfile("Evening")
        try app.rotation.configure(.init(interval: .hour), on: id)
        let advance = NextStudioWallpaper()
        advance.display = display
        _ = try await advance.perform()
        #expect(engine.hasSession(for: id, wallpaperID: first.id))
        let profile = ApplyStudioProfile()
        let profiles = try await ProfileChoiceQuery().entities(matching: "eve")
        profile.profile = try #require(profiles.first)
        _ = try await profile.perform()
        #expect(engine.hasSession(for: id, wallpaperID: second.id))
        #expect(app.rotation.nextChange[id] == nil)
    }
}

extension WallpaperStudioTests {
    @Test func rotationIgnoresAnUnmatchedRecycledDisplayNumber() throws {
        let storage = try temporaryStorage()
        defer { try? FileManager.default.removeItem(at: storage.rootURL) }
        let library = WallpaperLibrary(persistence: .init(metadataURL: storage.metadataURL))
        let engine = try isolatedEngine()
        let controller = WallpaperRotationController(engine: engine, library: library)
        let display = makeDisplay(id: "fallback-7", name: "External", x: 0)
        let item = try library.addAurora()
        var stale = WallpaperDisplayAssignment(displayIdentity: .init(persistentID: "fallback-7", vendorID: 999,
                                                                      modelID: 11, serialNumber: 123), wallpaperID: item.id)
        stale.rotation = .init()
        var next = library.state
        next.assignments = [stale]
        try library.commit(next)
        engine.handleTopologyChange(.compare(previous: [], current: [display]))
        controller.start()
        defer { controller.stop(); engine.shutdown() }
        #expect(controller.nextChange.isEmpty)
        #expect(throws: RotationError.self) { try controller.advance(display.id) }
        #expect(engine.wallpaperAssignments.isEmpty)
    }
}

extension WallpaperStudioTests {
    @Test func nativeCreatorPreservesCreditsSettingsAndTheCurrentDesktop() async throws {
        try await withTransfer { transfer, library, _, output in
            var settings = SceneStyle.dunes.preset
            settings.followsPointer = true
            let item = try library.createScene(title: "  Desert evening ", author: " Avery ", tags: ["Sand", "sand"], settings: settings)
            #expect(library.assignments.isEmpty)
            #expect(item.packageDefaults == settings && item.title == "Desert evening")
            #expect(item.author == "Avery" && item.tags == ["Sand"])
            let url = try await transfer.export(item, to: output)
            let manifest = try WallpaperPackage.load(at: url, appVersion: "0.1.0")
            #expect(manifest.schemaVersion == 4 && manifest.aurora == settings)
            #expect(try LocalDirectory.open(url).names(limit: 1) == ["manifest.json"])
            let importedLibrary = WallpaperLibrary(persistence: .init(metadataURL: output.appendingPathComponent("Imported.json")))
            let imported = try await importedLibrary.importPackage(from: url, using: transfer, approveUpdate: { _, _ in false })
            importedLibrary.load()
            #expect(importedLibrary.wallpapers.first?.auroraSettings == settings)
            #expect(imported.author == "Avery" && imported.tags == ["Sand"])
            settings.style = .ripples
            let edited = try library.updateAurora(settings, for: item.id)
            let variant = try await transfer.export(edited, to: output)
            let changed = try WallpaperPackage.load(at: variant, appVersion: "0.1.0")
            #expect(changed.author == "Avery" && changed.id != manifest.id && changed.aurora == settings)
            #expect(try WallpaperPackage.load(at: url, appVersion: "0.1.0") == manifest)
        }
    }

    @Test func nativeCreatorRejectsInvalidDraftWithoutSaving() throws {
        let storage = try temporaryStorage()
        defer { try? FileManager.default.removeItem(at: storage.rootURL) }
        let library = WallpaperLibrary(persistence: .init(metadataURL: storage.metadataURL))
        var invalid = SceneStyle.dunes.preset
        invalid.intensity = .infinity
        #expect(throws: WallpaperLibraryError.self) { try library.createScene(title: "Dunes", author: "", tags: [], settings: invalid) }
        #expect(throws: WallpaperLibraryError.self) { try library.createScene(title: " ", author: "", tags: [], settings: .defaults) }
        #expect(library.wallpapers.isEmpty)
        let classic = try library.createScene(title: "Silk", author: "", tags: [], settings: .defaults)
        #expect(classic.scenePackage?.schemaVersion == 2 && classic.author == "Local creator")
    }

    @Test func classicSceneEncodingAndExtendedManifestAdmission() throws {
        let data = try JSONEncoder().encode(AuroraSettings.defaults)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(object.keys) == ["violet", "teal", "speed", "intensity"])
        #expect(try JSONDecoder().decode(AuroraSettings.self, from: data) == .defaults)
        var settings = AuroraSettings.defaults
        settings.followsPointer = true
        let wrong = WallpaperPackage(schemaVersion: 2, id: "test.scene", revision: 1, title: "Sky", author: "Me",
                                     type: "aurora", entrypoint: "", preview: "", tags: [], minimumAppVersion: "0.1.0",
                                     aurora: settings)
        let bytes = try JSONEncoder().encode(wrong)
        #expect(throws: PackageValidationError.invalidManifest) { try WallpaperPackage.validate(bytes, appVersion: "0.1.0") }
        var extended = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        extended["schemaVersion"] = 4
        var properties = try #require(extended["aurora"] as? [String: Any])
        properties["style"] = "other"
        extended["aurora"] = properties
        let unknown = try JSONSerialization.data(withJSONObject: extended)
        #expect(throws: PackageValidationError.invalidManifest) { try WallpaperPackage.validate(unknown, appVersion: "0.1.0") }
    }

    @Test func pointerMappingUsesSharedCanvasCoordinatesAcrossDisplayBoundaries() {
        let bounds = CGRect(x: 10, y: -15, width: 100, height: 200)
        let full = SIMD4<Float>(0, 0, 1, 1)
        #expect(ScenePointer.offset(at: .init(x: 60, y: 85), bounds: bounds, flipped: false, viewport: full) == .zero)
        #expect(ScenePointer.offset(at: .init(x: 10, y: -15), bounds: bounds, flipped: false, viewport: full) == SIMD2(-1, 1))
        #expect(ScenePointer.offset(at: .init(x: 10, y: -15), bounds: bounds, flipped: true, viewport: full) == SIMD2(-1, -1))
        let left = ScenePointer.offset(at: .init(x: 160, y: 85), bounds: bounds, flipped: false, viewport: .init(0, 0, 0.5, 1))
        let right = ScenePointer.offset(at: .init(x: 60, y: 85), bounds: bounds, flipped: false, viewport: .init(0.5, 0, 0.5, 1))
        #expect(left == SIMD2(0.5, 0) && left == right)
        #expect(ScenePointer.offset(at: .init(x: -90, y: 80), bounds: bounds, flipped: false, viewport: full) == .zero)
        #expect(ScenePointer.offset(at: .zero, bounds: .zero, flipped: false, viewport: full) == .zero)
    }

    @Test func videoCreatorRoundTripsSelectedCoverCreditsAndOriginalMovie() async throws {
        try await withTransfer { transfer, library, source, output in
            let url = source.appendingPathComponent("content/loop.mp4")
            let item = try await library.importMovie(from: url, in: transfer.storage)
            let original = try Data(contentsOf: url)
            let options = try VideoPackageOptions(title: "Water", author: "River", tags: ["Water", "water"], coverFraction: 1)
            let package = try await transfer.export(item, to: output, videoOptions: options)
            let manifest = try WallpaperPackage.load(at: package, appVersion: "0.1.0")
            #expect(manifest.title == "Water" && manifest.author == "River" && manifest.tags == ["Water"])
            #expect(try Data(contentsOf: package.appendingPathComponent(manifest.entrypoint)) == original)
            let expected = try await VideoThumbnailGenerator().jpeg(from: url, fraction: 1)
            #expect(try Data(contentsOf: package.appendingPathComponent(manifest.preview)) == expected)
            let imported = try await library.importPackage(from: package, using: transfer, approveUpdate: { _, _ in false })
            #expect(imported.title == "Water" && imported.author == "River")
            await #expect(throws: PackageTransferError.destinationExists) {
                try await transfer.export(item, to: output, videoOptions: options)
            }
            await #expect(throws: PackageTransferError.invalidPackage) {
                try await transfer.export(imported, to: output, videoOptions: options)
            }
            #expect(try Data(contentsOf: url) == original)
            #expect(library.wallpaper(withID: item.id)?.title == item.title)
        }
    }

    @Test func videoCreatorValidatesMetadataAndCoverBounds() throws {
        for invalid in [Double.nan, .infinity, -0.01, 1.01] {
            #expect(throws: VideoThumbnailError.self) { try VideoPackageOptions(title: "Film", author: "Me", tags: [], coverFraction: invalid) }
        }
        #expect(throws: WallpaperLibraryError.self) { try VideoPackageOptions(title: " ", author: "Me", tags: [], coverFraction: nil) }
    }
}

extension WallpaperStudioTests {
    @Test func savingASceneCopyStartsFromTheDraftAndKeepsTheOriginalIndependent() throws {
        let storage = try temporaryStorage()
        defer { try? FileManager.default.removeItem(at: storage.rootURL) }
        let library = WallpaperLibrary(persistence: .init(metadataURL: storage.metadataURL))
        let original = try library.createScene(title: String(repeating: "🌙", count: 40), author: "Sam",
                                               tags: ["night, sky"], settings: SceneStyle.dunes.preset)
        var adjusted = original.auroraSettings
        adjusted.style = .ripples
        let draft = SceneCreationDraft(copying: original, settings: adjusted)
        let copy = try library.createScene(title: draft.title, author: draft.author, tags: draft.tags, settings: draft.settings)
        #expect(copy.id != original.id && copy.contentID != original.contentID)
        #expect(copy.title.hasSuffix(" Copy") && copy.title.utf8.count <= 160)
        #expect(copy.auroraSettings == adjusted && copy.tags == ["night, sky"])
        #expect(library.wallpaper(withID: original.id)?.auroraSettings == SceneStyle.dunes.preset)
    }
}
