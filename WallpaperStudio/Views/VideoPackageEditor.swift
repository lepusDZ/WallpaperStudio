import AVFoundation
import SwiftUI

struct VideoPackageEditor: View {
    let item: Wallpaper
    let assetURL: (Wallpaper) throws -> URL
    let export: (VideoPackageOptions?) -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var author: String
    @State private var tags: String
    @State private var customFrame = false
    @State private var fraction = 0.0
    @State private var duration = 0.0
    @State private var preview: NSImage?
    @State private var ready = false
    @State private var loadedFraction: Double?
    @State private var failure: String?

    init(item: Wallpaper, assetURL: @escaping (Wallpaper) throws -> URL,
         export: @escaping (VideoPackageOptions?) -> Bool) {
        self.item = item
        self.assetURL = assetURL
        self.export = export
        _title = State(initialValue: item.title)
        _author = State(initialValue: item.author ?? "")
        _tags = State(initialValue: item.tags.joined(separator: "\n"))
    }

    private var coverFraction: Double? { customFrame ? fraction : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Export Video Wallpaper").font(.title2.bold())
            Color.black.aspectRatio(16.0 / 8, contentMode: .fit)
                .overlay {
                    if let preview { Image(nsImage: preview).resizable().scaledToFit() }
                    else if failure == nil { ProgressView() }
                }
                .clipShape(.rect(cornerRadius: 8))
                .accessibilityLabel("Package cover preview")
            Form {
                TextField("Title", text: $title)
                TextField("Author", text: $author, prompt: Text("Unknown"))
                TextField("Tags", text: $tags, prompt: Text("One per line"), axis: .vertical)
                    .lineLimit(1...3)
                Toggle("Choose cover frame", isOn: $customFrame)
                if customFrame {
                    Slider(value: $fraction, in: 0...1) { Text("Frame") }
                        .accessibilityValue(frameTime)
                    Text(frameTime).font(.caption.monospacedDigit())
                }
            }
            if item.videoOverride != nil {
                Text("The package includes the original movie. Playback and framing edits stay on this Mac.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if let failure { Text(failure).font(.callout).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Choose Folder…", action: chooseFolder).keyboardShortcut(.defaultAction)
                    .disabled(!ready || loadedFraction != coverFraction || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20).frame(width: 450)
        .task(id: coverFraction) { await loadCover() }
    }

    private var frameTime: String {
        Duration.seconds(fraction * duration).formatted(.time(pattern: .minuteSecond(padMinuteToLength: 1, fractionalSecondsLength: 1)))
    }

    private func loadCover() async {
        let requested = coverFraction
        ready = false
        failure = nil
        do {
            // Coalesce slider input before opening a decoder.
            try await Task.sleep(for: .milliseconds(130))
            let url = try assetURL(item)
            if duration == 0 {
                let time = try await AVURLAsset.wallpaperMovie(url).load(.duration)
                try Task.checkCancellation()
                guard time.seconds.isFinite, time.seconds > 0 else { throw VideoThumbnailError.invalidPosition }
                duration = time.seconds
            }
            let data = try await VideoThumbnailGenerator().jpeg(from: url, fraction: requested)
            try Task.checkCancellation()
            guard let image = NSImage(data: data) else { throw VideoThumbnailError.couldNotWriteImage }
            preview = image
            loadedFraction = requested
            ready = true
        } catch {
            if !Task.isCancelled { preview = nil; failure = error.localizedDescription }
        }
    }

    private func chooseFolder() {
        do {
            let credit = author.trimmingCharacters(in: .whitespacesAndNewlines)
            let options = try VideoPackageOptions(title: title, author: credit.isEmpty ? "Unknown" : credit,
                                                  tags: tags.split(whereSeparator: \.isNewline).map(String.init),
                                                  coverFraction: coverFraction)
            let basic = options.title == item.title && options.author == "Unknown" &&
                        options.tags.isEmpty && options.coverFraction == nil
            if export(basic ? nil : options) { dismiss() }
        } catch { failure = error.localizedDescription }
    }
}
