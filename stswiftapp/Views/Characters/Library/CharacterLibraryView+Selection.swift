import SwiftUI

extension CharacterLibraryView {
    var selectedCharacters: [STCharacter] {
        store.characters.filter { selected.contains($0.id) }
    }

    func endSelection() {
        isSelecting = false
        selected = []
    }

    @ToolbarContentBuilder
    var selectionToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .bottomBar) {
            let none = selected.isEmpty
            Button { setFavoriteForSelection(true) } label: { Label("Favorite", systemImage: "star") }
                .disabled(none)
            Spacer()
            Button { setFavoriteForSelection(false) } label: { Label("Unfavorite", systemImage: "star.slash") }
                .disabled(none)
            Spacer()
            Menu {
                tagButtons { addTag($0) }
            } label: {
                Label("Add tag…", systemImage: "tag")
            }
            .disabled(none)
            Spacer()
            Menu {
                tagButtons { removeTag($0) }
            } label: {
                Label("Remove tag…", systemImage: "tag.slash")
            }
            .disabled(none)
            Spacer()
            Button(role: .destructive) { showDeleteDialog = true } label: { Label("Delete…", systemImage: "trash") }
                .disabled(none)
        }
    }

    @ViewBuilder
    private func tagButtons(_ action: @escaping (STTag) -> Void) -> some View {
        if store.tags.isEmpty {
            Text("No tags yet. Create one in Manage tags.")
        } else {
            ForEach(store.tags) { tag in
                Button(tag.name) { action(tag) }
            }
        }
    }

    private func setFavoriteForSelection(_ favorite: Bool) {
        let targets = selectedCharacters.filter { $0.fav != favorite }
        guard !targets.isEmpty else { endSelection(); return }
        runBatch(targets, failureVerb: "update") { try await store.setFavorite($0, favorite) }
    }

    private func addTag(_ tag: STTag) {
        let avatars = selectedCharacters.map(\.avatar)
        runTagChange { try await store.addTag(tag.id, to: avatars) }
    }

    private func removeTag(_ tag: STTag) {
        let avatars = selectedCharacters.map(\.avatar)
        runTagChange { try await store.removeTag(tag.id, from: avatars) }
    }

    func deleteSelected(deleteChats: Bool) {
        runBatch(selectedCharacters, failureVerb: "delete") { try await store.delete($0, deleteChats: deleteChats) }
    }

    private func runTagChange(_ change: @escaping () async throws -> Void) {
        Task {
            isBusy = true
            defer { isBusy = false }
            do { try await change(); endSelection() } catch { store.errorMessage = error.localizedDescription }
        }
    }

    /// Run `operation` for each character, keep going after failures and report them together.
    private func runBatch(
        _ items: [STCharacter], failureVerb: String, _ operation: @escaping (STCharacter) async throws -> Void
    ) {
        Task {
            isBusy = true
            defer { isBusy = false }
            var failed: [STCharacter] = []
            var firstError: String?
            for character in items {
                do { try await operation(character) } catch {
                    failed.append(character)
                    firstError = firstError ?? error.localizedDescription
                }
            }
            if failed.isEmpty {
                endSelection()
            } else {
                selected = Set(failed.map(\.id))
                let names = failed.prefix(3).map(\.name).joined(separator: ", ")
                store.errorMessage = "Couldn't \(failureVerb) \(failed.count) of \(items.count) characters (\(names)\(failed.count > 3 ? ", …" : "")). \(firstError ?? "")"
            }
        }
    }
}
