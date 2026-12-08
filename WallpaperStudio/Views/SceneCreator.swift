import SwiftUI

struct SceneCreationDraft: Identifiable {
    let id = UUID()
    let settings: AuroraSettings
    let title: String
    let author: String
    let tags: [String]

    init(template: SceneStyle) {
        settings = template.preset
        title = template.title
        author = ""
        tags = []
    }

    init(copying wallpaper: Wallpaper, settings: AuroraSettings) {
        self.settings = settings
        var base = wallpaper.title
        while base.utf8.count > 155 { base.removeLast() }
        title = base + " Copy"
        author = wallpaper.author ?? ""
        tags = wallpaper.tags
    }
}

struct SceneCreator: View {
    let policy: PerformancePolicy
    let save: (String, String, [String], AuroraSettings) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var settings: AuroraSettings
    @State private var title: String
    @State private var author = ""
    @State private var tags = ""
    @State private var versions: [SceneStyle: AuroraSettings] = [:]
    @State private var failure: String?

    init(draft: SceneCreationDraft, policy: PerformancePolicy,
         save: @escaping (String, String, [String], AuroraSettings) throws -> Void) {
        self.policy = policy
        self.save = save
        _title = State(initialValue: draft.title)
        _settings = State(initialValue: draft.settings)
        _author = State(initialValue: draft.author)
        _tags = State(initialValue: draft.tags.joined(separator: "\n"))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Create Scene").font(.title2.bold())
            WallpaperPreview(source: .aurora, auroraSettings: settings, policy: policy, onWindowClose: {})
                .aspectRatio(16.0 / 7, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 10))
                .accessibilityLabel("Preview of \(settings.style.title)")
            Picker("Template", selection: Binding(get: { settings.style }, set: selectTemplate)) {
                ForEach(SceneStyle.allCases) { Text($0.title).tag($0) }
            }.pickerStyle(.segmented)
            Form {
                TextField("Name", text: $title)
                SceneAppearanceFields(draft: $settings)
                DisclosureGroup("Credits and tags") {
                    TextField("Author", text: $author, prompt: Text("Local creator"))
                    TextField("Tags", text: $tags, prompt: Text("One per line"), axis: .vertical)
                        .lineLimit(1...3)
                }
            }
            if let failure { Text(failure).font(.callout).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add to Library", action: create)
                    .keyboardShortcut(.defaultAction)
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(20).frame(width: 470)
    }

    private func selectTemplate(_ style: SceneStyle) {
        versions[settings.style] = settings
        if title == settings.style.title { title = style.title }
        settings = versions[style] ?? style.preset
    }

    private func create() {
        do {
            try save(title, author, tags.split(whereSeparator: \.isNewline).map(String.init), settings)
            dismiss()
        } catch { failure = error.localizedDescription }
    }
}
