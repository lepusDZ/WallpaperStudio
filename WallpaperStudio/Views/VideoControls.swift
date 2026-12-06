import AVFoundation
import SwiftUI

struct VideoControls: View {
    let item: Wallpaper
    let assetURL: (Wallpaper) throws -> URL
    let save: (VideoAppearance) throws -> Void

    @State private var draft = VideoAppearance()
    @State private var trim = false
    @State private var start = 0.0
    @State private var end = 0.0
    @State private var duration: Double?
    @State private var error: String?

    var body: some View {
        DisclosureGroup("Playback and framing") {
            VStack(alignment: .leading) {
                Picker("Speed", selection: $draft.speed) {
                    ForEach(VideoAppearance.Speed.allCases, id: \.self) { speed in
                        Text("\(speed.rawValue.formatted())×").tag(speed)
                    }
                }
                Toggle("Mirror horizontally", isOn: $draft.mirrored)
                Toggle("Flip vertically", isOn: $draft.flipped)
                Slider(value: $draft.zoom, in: 1...3, step: 0.05) { Text("Zoom") }
                if draft.zoom > 1 {
                    Slider(value: $draft.horizontal, in: -1...1) { Text("Horizontal position") }
                    Slider(value: $draft.vertical, in: -1...1) { Text("Vertical position") }
                }
                Toggle("Trim loop", isOn: $trim).disabled(duration == nil && !trim)
                if trim {
                    TextField("Start (seconds)", value: $start, format: .number)
                    TextField("End (seconds)", value: $end, format: .number)
                }
                HStack {
                    Button("Save Playback") {
                        var next = draft
                        next.loop = trim ? .init(start: start, end: end) : nil
                        do {
                            if trim && (duration == nil || end > (duration ?? 0)) { throw VideoImportError.invalidAppearance }
                            try save(next)
                            error = nil
                        } catch { self.error = error.localizedDescription }
                    }
                    Button("Reset") {
                        do { try save(VideoAppearance()); restore(VideoAppearance()); error = nil }
                        catch { self.error = error.localizedDescription }
                    }
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
        }
        .onChange(of: item.videoAppearance, initial: true) { _, value in restore(value) }
        .task(id: item.assetRelativePath) {
            duration = nil
            guard let url = try? assetURL(item),
                  let time = try? await AVURLAsset.wallpaperMovie(url).load(.duration),
                  !Task.isCancelled, time.seconds.isFinite, time.seconds > 0 else { return }
            duration = time.seconds
            if !trim { end = time.seconds }
        }
    }

    private func restore(_ value: VideoAppearance) {
        draft = value
        trim = value.loop != nil
        start = value.loop?.start ?? 0
        end = value.loop?.end ?? duration ?? 0
    }
}
