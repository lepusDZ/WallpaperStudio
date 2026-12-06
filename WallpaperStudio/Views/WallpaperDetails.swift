import AVFoundation
import SwiftUI

struct WallpaperEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var author: String
    @State private var tags: String
    @State private var error: String?

    let item: Wallpaper
    let save: (String, String?, [String]) throws -> Void

    init(item: Wallpaper, save: @escaping (String, String?, [String]) throws -> Void) {
        self.item = item
        self.save = save
        _title = State(initialValue: item.title)
        _author = State(initialValue: item.author ?? "")
        _tags = State(initialValue: item.tags.joined(separator: "\n"))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(item.contentID == nil ? "Rename Wallpaper" : "Edit Details").font(.title2.bold())
            Form {
                TextField("Title", text: $title)
                if item.author != nil {
                    TextField("Author", text: $author)
                    TextField("Tags", text: $tags, axis: .vertical)
                        .lineLimit(2...5)
                    Text(item.type == .aurora ? "One tag per line. Exporting edits creates a local variant." : "One tag per line. Edits stay in your library and won’t change the exported package.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if let error { Text(error).foregroundStyle(.red).font(.callout) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    do {
                        let values = tags.split(whereSeparator: \.isNewline).map(String.init)
                        try save(title, item.author == nil ? nil : author, values)
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20).frame(width: 430)
    }
}

struct WallpaperDetails: View {
    let item: Wallpaper
    let assetURL: (Wallpaper) -> URL?

    @State private var expanded = false
    @State private var media: MovieInfo?

    var body: some View {
        DisclosureGroup("File Details", isExpanded: $expanded) {
            if expanded {
                VStack(alignment: .leading, spacing: 6) {
                    LabeledContent("File", value: item.originalFilename)
                    LabeledContent("Added", value: item.createdAt.formatted(date: .abbreviated, time: .omitted))
                    if let receipt = item.package {
                        LabeledContent("Package", value: receipt.contentID)
                        LabeledContent("Revision", value: String(receipt.revision))
                    }
                    if let size = media?.size { LabeledContent("Size", value: size) }
                    if let dimensions = media?.dimensions { LabeledContent("Resolution", value: dimensions) }
                    if let duration = media?.duration { LabeledContent("Duration", value: duration) }
                }
                .textSelection(.enabled)
                .font(.callout)
                .padding(.top, 6)
                .task(id: item.assetRelativePath) {
                    media = nil
                    guard let url = assetURL(item) else { return }
                    let info = await MovieInfo.read(url)
                    if !Task.isCancelled { media = info }
                }
            }
        }
    }
}

private struct MovieInfo: Sendable {
    var size: String?
    var dimensions: String?
    var duration: String?

    static func read(_ url: URL) async -> Self {
        var info = Self()
        if let bytes = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize {
            info.size = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
        }
        let asset = AVURLAsset.wallpaperMovie(url)
        if let time = try? await asset.load(.duration), time.seconds.isFinite, time.seconds >= 0 {
            info.duration = time.seconds.formatted(.number.precision(.fractionLength(0...2))) + " s"
        }
        guard !Task.isCancelled,
              let track = try? await asset.loadTracks(withMediaType: .video).first,
              let size = try? await track.load(.naturalSize),
              let transform = try? await track.load(.preferredTransform) else { return info }
        let bounds = CGRect(origin: .zero, size: size).applying(transform)
        if bounds.width.isFinite, bounds.height.isFinite, bounds.width > 0, bounds.height > 0 {
            info.dimensions = String(format: "%.0f × %.0f", Double(bounds.width), Double(bounds.height))
        }
        return info
    }
}

struct ImportSummary: View {
    @Environment(\.dismiss) private var dismiss
    let report: ImportReport
    let retry: ([URL]) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Imported \(report.completed) of \(report.rows.count)").font(.title2.bold())
            List(report.rows) { row in
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.name).lineLimit(1).truncationMode(.middle)
                    Text(row.outcome.message).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
            .frame(height: min(320, CGFloat(report.rows.count) * 55 + 44))
            HStack {
                Spacer()
                if !report.retryURLs.isEmpty {
                    Button("Retry Unfinished") { dismiss(); retry(report.retryURLs) }
                }
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20).frame(width: 460)
    }
}
