import SwiftUI

extension CharacterLibraryView {
    @ViewBuilder
    func content(_ visible: [STCharacter]) -> some View {
        if store.characters.isEmpty {
            if store.isLoading {
                ProgressView("Loading characters…")
            } else {
                ContentUnavailableView {
                    Label("No characters", systemImage: "person.crop.rectangle.stack")
                } description: {
                    Text("Create a character or import one to get started.")
                } actions: {
                    Button("Create character") { path.append(.create) }
                    Button("Import") { actions.presentImport() }
                }
            }
        } else if visible.isEmpty {
            if filter.isActive {
                ContentUnavailableView {
                    Label("No matches", systemImage: "line.3.horizontal.decrease.circle")
                } description: {
                    Text("No characters match the current filters.")
                } actions: {
                    Button("Clear filters") { filter.clear() }
                }
            } else {
                ContentUnavailableView.search(text: filter.searchText)
            }
        } else if layout == .list {
            listLayout(visible)
        } else {
            gridLayout(visible)
        }
    }

    private func selectionState(_ character: STCharacter) -> Bool? {
        isSelecting ? selected.contains(character.id) : nil
    }

    private func listLayout(_ visible: [STCharacter]) -> some View {
        List {
            ForEach(visible) { character in
                Button { tap(character) } label: {
                    CharacterListRow(
                        character: character, tags: store.tags(for: character),
                        selection: selectionState(character)
                    )
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                    if !isSelecting {
                        Button { toggleFavorite(character) } label: {
                            Label(character.fav ? "Unfavorite" : "Favorite",
                                  systemImage: character.fav ? "star.slash" : "star")
                        }
                        .tint(.yellow)
                    }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    if !isSelecting {
                        Button { actions.delete(character) } label: { Label("Delete", systemImage: "trash") }
                            .tint(.red)
                    }
                }
                .contextMenu { if !isSelecting { menuItems(character) } }
            }
        }
        .listStyle(.plain)
    }

    private func gridLayout(_ visible: [STCharacter]) -> some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 112, maximum: 150), spacing: 12)], spacing: 16) {
                ForEach(visible) { character in
                    Button { tap(character) } label: {
                        CharacterGridCard(character: character, selection: selectionState(character))
                    }
                    .buttonStyle(.plain)
                    .contextMenu { if !isSelecting { menuItems(character) } }
                }
            }
            .padding()
        }
    }

    @ViewBuilder
    private func menuItems(_ character: STCharacter) -> some View {
        Button { path.append(.chat(character)) } label: { Label("Chat", systemImage: "bubble.left.and.bubble.right") }
        Button { path.append(.edit(character)) } label: { Label("Edit", systemImage: "pencil") }
        Button { toggleFavorite(character) } label: {
            Label(character.fav ? "Unfavorite" : "Favorite", systemImage: character.fav ? "star.slash" : "star")
        }
        Divider()
        CharacterActionsMenuContent(character: character, coordinator: actions)
    }

    private func tap(_ character: STCharacter) {
        if isSelecting {
            if selected.contains(character.id) { selected.remove(character.id) } else { selected.insert(character.id) }
        } else {
            path.append(.profile(character))
        }
    }

    func toggleFavorite(_ character: STCharacter) {
        Task {
            do { try await store.setFavorite(character, !character.fav) }
            catch { store.errorMessage = error.localizedDescription }
        }
    }
}
