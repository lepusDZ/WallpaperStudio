import SwiftUI

struct WallpaperStarters: View {
    let hasTidalLines: Bool
    let createScene: (SceneStyle) -> Void
    let openTidalLines: () -> Void
    let query: String

    var body: some View {
        let styles = SceneStyle.allCases.filter { query.isEmpty || ($0.title + " Metal scene").localizedStandardContains(query) }
        let tide = query.isEmpty || "Tidal Lines Web".localizedStandardContains(query)
        if !styles.isEmpty || tide {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 158, maximum: 260))], alignment: .leading, spacing: 16) {
                    ForEach(styles) { style in
                        card(style.title, detail: "Metal scene", button: "Customize…",
                             cover: nil, settings: style.preset) { createScene(style) }
                    }
                    if tide {
                        card("Tidal Lines", detail: "Moving contours · Web scene", button: hasTidalLines ? "Open" : "Add to Library",
                             cover: WebContent.demoURL?.appendingPathComponent("preview.png"), action: openTidalLines)
                    }
                }.padding()
            }
        } else {
            ContentUnavailableView.search(text: query)
        }
    }

    private func card(_ title: String, detail: String, button: String, cover: URL?, settings: AuroraSettings = .defaults, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            WallpaperThumbnailView(thumbnailURL: cover, settings: settings).clipShape(.rect(cornerRadius: 8))
            Text(title).font(.headline)
            Text(detail).font(.caption).foregroundStyle(.secondary)
            Button(button, action: action).accessibilityLabel("\(button), \(title)")
        }
    }
}
