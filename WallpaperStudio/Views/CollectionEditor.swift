import SwiftUI

struct CollectionDraft: Identifiable {
    let id = UUID()
    let original: WallpaperCollection?
    let members: Set<UUID>
}

struct CollectionEditor: View {
    @ObservedObject var library: WallpaperLibrary
    let draft: CollectionDraft
    let select: (UUID) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var members: Set<UUID>
    @State private var query = ""
    @State private var failure: String?

    init(library: WallpaperLibrary, draft: CollectionDraft, select: @escaping (UUID) -> Void) {
        self.library = library
        self.draft = draft
        self.select = select
        _title = State(initialValue: draft.original?.name ?? "")
        _members = State(initialValue: draft.members)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(draft.original == nil ? "New Collection" : "Edit Collection").font(.title2.bold())
            TextField("Collection name", text: $title)
            Divider()
            TextField("Find wallpapers", text: $query)
            let choices = library.state.visible(query: query, favoritesOnly: false, sortByName: true)
            List(choices) { item in
                Toggle(item.title, isOn: Binding(get: { members.contains(item.id) }, set: { selected in
                    if selected { members.insert(item.id) } else { members.remove(item.id) }
                })).toggleStyle(.checkbox)
            }
            .overlay {
                if choices.isEmpty {
                    if query.isEmpty { Text("Import wallpapers to add them here.").foregroundStyle(.secondary) }
                    else { ContentUnavailableView.search(text: query) }
                }
            }
            if let failure { Text(failure).font(.callout).foregroundStyle(.red) }
            HStack {
                Text("\(members.count) selected").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(draft.original == nil ? "Create" : "Save") {
                    do {
                        let id: UUID
                        if let original = draft.original {
                            try library.updateCollection(original, title: title, members: members)
                            id = original.id
                        } else { id = try library.createCollection(title, members: members) }
                        select(id)
                        dismiss()
                    } catch { failure = error.localizedDescription }
                }.keyboardShortcut(.defaultAction)
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(20).frame(minWidth: 380, idealWidth: 410, minHeight: 360, idealHeight: 440)
    }
}
