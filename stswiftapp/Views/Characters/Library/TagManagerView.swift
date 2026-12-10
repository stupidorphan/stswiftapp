import SwiftUI

/// Create, rename, recolor and delete library tags.
struct TagManagerView: View {
    @State private var store = CharacterLibraryStore.shared
    @State private var showCreate = false
    @State private var editing: STTag?
    @State private var pendingDelete: STTag?

    private var counts: [String: Int] {
        CharacterLibraryQuery.usageCounts(characters: store.characters, tagMap: store.tagMap)
    }

    var body: some View {
        let counts = counts
        List {
            ForEach(store.tags) { tag in
                Button { editing = tag } label: {
                    HStack {
                        TagChip(tag: tag)
                        Spacer()
                        Text(usageText(counts[tag.id] ?? 0))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) { pendingDelete = tag } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
                .contextMenu {
                    Button { editing = tag } label: { Label("Edit", systemImage: "pencil") }
                    Button(role: .destructive) { pendingDelete = tag } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
        }
        .overlay {
            if store.tags.isEmpty {
                if store.isLoading {
                    ProgressView()
                } else {
                    ContentUnavailableView {
                        Label("No tags", systemImage: "tag")
                    } description: {
                        Text("Tags help you organize and filter your characters.")
                    } actions: {
                        Button("Create tag") { showCreate = true }
                    }
                }
            }
        }
        .navigationTitle("Manage tags")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showCreate = true } label: { Label("Create tag", systemImage: "plus") }
            }
        }
        .refreshable { await store.refresh() }
        .task { if store.tags.isEmpty { await store.refresh() } }
        .alert("Something went wrong", isPresented: Binding(
            get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.errorMessage ?? "")
        }
        .sheet(isPresented: $showCreate) { TagEditorSheet(mode: .create(name: "")) }
        .sheet(item: $editing) { tag in TagEditorSheet(mode: .edit(tag)) }
        .confirmationDialog(
            "Delete this tag?", isPresented: Binding(
                get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }
            ), titleVisibility: .visible, presenting: pendingDelete
        ) { tag in
            Button("Delete \"\(tag.name)\"", role: .destructive) { delete(tag) }
        } message: { tag in
            let n = counts[tag.id] ?? 0
            Text(n == 0
                 ? "The tag will be removed."
                 : "The tag will be removed from \(usageText(n)). The characters are not deleted.")
        }
    }

    private func usageText(_ count: Int) -> String {
        count == 1 ? "1 character" : "\(count) characters"
    }

    private func delete(_ tag: STTag) {
        Task {
            do { try await store.deleteTag(tag) } catch { store.errorMessage = error.localizedDescription }
        }
    }
}
