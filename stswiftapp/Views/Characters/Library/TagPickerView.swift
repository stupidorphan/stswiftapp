import SwiftUI

/// Choose library tags (ids, in order), with the option to create a new tag.
/// Edits only the binding; the caller saves it.
///
/// Push it as a screen, or pass `embedded: true` to use it inside a `Form`: it then
/// contributes plain rows (a search field, the tags and a "Create tag" button) with no
/// list or title of its own.
struct TagPickerView: View {
    @Binding var selection: [String]
    var embedded = false

    @State private var store = CharacterLibraryStore.shared
    @State private var searchText = ""
    @State private var showCreate = false

    private var visibleTags: [STTag] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return store.tags }
        return store.tags.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        Group {
            if embedded {
                rows
            } else {
                List { rows }
                    .navigationTitle("Tags")
                    .navigationBarTitleDisplayMode(.inline)
                    .searchable(text: $searchText, prompt: "Search tags")
            }
        }
        .task { if store.tags.isEmpty && !store.isLoading { await store.refresh() } }
        .sheet(isPresented: $showCreate) {
            TagEditorSheet(mode: .create(name: searchText.trimmingCharacters(in: .whitespacesAndNewlines))) { tag in
                if !selection.contains(tag.id) { selection.append(tag.id) }
                searchText = ""
            }
        }
    }

    @ViewBuilder private var rows: some View {
        if embedded {
            TextField("Search tags", text: $searchText)
                .autocorrectionDisabled()
        }
        ForEach(visibleTags) { tag in
            Button { toggle(tag) } label: {
                HStack {
                    TagChip(tag: tag)
                    Spacer()
                    if selection.contains(tag.id) {
                        Image(systemName: "checkmark").foregroundStyle(.tint)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selection.contains(tag.id) ? .isSelected : [])
        }
        if visibleTags.isEmpty {
            Text(store.tags.isEmpty ? "No tags yet" : "No matching tags")
                .foregroundStyle(.secondary)
        }
        Button { showCreate = true } label: {
            Label("Create tag", systemImage: "plus")
        }
    }

    private func toggle(_ tag: STTag) {
        if let index = selection.firstIndex(of: tag.id) {
            selection.remove(at: index)
        } else {
            selection.append(tag.id)
        }
    }
}
