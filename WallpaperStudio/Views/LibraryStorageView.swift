import SwiftUI

struct LibraryStorageView: View {
    @Environment(\.dismiss) private var dismiss
    let items: [Wallpaper]
    let onBackup: () -> Void

    let storage: WallpaperStorage
    @State private var report: MediaInspector.StorageReport?
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Library Storage").font(.title2.bold())
            if let report {
                Text("\(ByteCountFormatter.string(fromByteCount: report.bytes, countStyle: .file)) in managed files")
                Text("Duplicate image and movie entries have identical SHA-256 digests.")
                List {
                    if report.duplicateGroups.isEmpty { Text("No duplicate media found") }
                    ForEach(report.duplicateGroups.indices, id: \.self) { index in
                        let group = report.duplicateGroups[index]
                        Section(group[0].originalFilename) { ForEach(group) { Text($0.title) } }
                    }
                }
                if report.unreadable > 0 { Text("\(report.unreadable) entries could not be checked.") }
            } else if let failure { Text(failure) }
            else { ProgressView("Checking managed files…") }
            Text("For a complete backup, reveal the library, quit Wallpaper Studio, then copy the entire WallpaperStudio folder. Restore it while the app is closed.")
            HStack {
                Button("Reveal Library for Backup", action: onBackup)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.task(id: items) {
            report = nil
            failure = nil
            do {
                let result = try await MediaInspector.shared.inspect(items, storage: storage)
                try Task.checkCancellation()
                report = result
            } catch is CancellationError { }
            catch { failure = error.localizedDescription }
        }.padding().frame(width: 510, height: 380)
    }
}
