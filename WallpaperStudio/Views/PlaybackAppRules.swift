import SwiftUI
import UniformTypeIdentifiers

struct PlaybackAppRules: View {
    @ObservedObject var engine: WallpaperEngine
    @State private var issue: String?

    var body: some View {
        Section {
            ForEach(engine.pausedApps.keys.sorted {
                (engine.pausedApps[$0] ?? $0).localizedStandardCompare(engine.pausedApps[$1] ?? $1) == .orderedAscending
            }, id: \.self) { id in
                HStack {
                    Text(engine.pausedApps[id] ?? id)
                    Spacer()
                    Button("Remove", systemImage: "minus.circle") { engine.setPausedApp(id, name: nil) }
                        .labelStyle(.iconOnly).accessibilityLabel("Remove rule for \(engine.pausedApps[id] ?? id)")
                }
            }
            Button("Choose Application…", systemImage: "plus", action: chooseApp)
            if let issue { Text(issue).font(.callout).foregroundStyle(.red) }
        } header: { Text("Pause while using") }
          footer: { Text("Animation and rotation pause while a selected app is in front.") }
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = FileManager.default.urls(for: .applicationDirectory, in: .localDomainMask).first
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let id = Bundle(url: url)?.bundleIdentifier else {
            issue = "Choose an application with a bundle identifier."
            return
        }
        engine.setPausedApp(id, name: url.deletingPathExtension().lastPathComponent)
        issue = nil
    }
}
