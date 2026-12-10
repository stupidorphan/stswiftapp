import SwiftUI

/// Screens pushed from the library.
enum LibraryRoute: Hashable {
    case profile(STCharacter)
    case chat(STCharacter)
    case edit(STCharacter)
    case create
    case tagManager
}

enum LibraryLayout: String {
    case list, grid
}

/// Root of the Characters tab. Owned by the Library work area.
struct CharacterLibraryView: View {
    @State var store = CharacterLibraryStore.shared
    @State var actions = CharacterActionCoordinator()
    @State var path: [LibraryRoute] = []
    @State var filter = CharacterLibraryFilter()
    @State var isSelecting = false
    @State var selected: Set<String> = []
    @State var isBusy = false
    @State var showDeleteDialog = false

    @AppStorage("characterLibrary.sort") var sortRaw = CharacterSortOption.nameAscending.rawValue
    @AppStorage("characterLibrary.favoritesFirst") var favoritesFirst = false
    @AppStorage("characterLibrary.matchAllTags") var matchAllTags = false
    @AppStorage("characterLibrary.layout") var layoutRaw = LibraryLayout.list.rawValue

    var sort: CharacterSortOption { CharacterSortOption(rawValue: sortRaw) ?? .nameAscending }
    var layout: LibraryLayout { LibraryLayout(rawValue: layoutRaw) ?? .list }

    var visibleCharacters: [STCharacter] {
        var effective = filter
        effective.matchAllTags = matchAllTags
        return CharacterLibraryQuery.apply(
            to: store.characters, tags: store.tags, tagMap: store.tagMap,
            filter: effective, sort: sort, favoritesFirst: favoritesFirst
        )
    }

    var body: some View {
        NavigationStack(path: $path) {
            let visible = visibleCharacters
            content(visible)
                .safeAreaInset(edge: .top, spacing: 0) {
                    if !store.characters.isEmpty {
                        LibraryFilterBar(filter: $filter, tags: store.tags)
                    }
                }
                .navigationTitle(isSelecting ? "\(selected.count) selected" : "Characters")
                .navigationBarTitleDisplayMode(isSelecting ? .inline : .automatic)
                .searchable(text: $filter.searchText, prompt: "Search characters")
                .toolbar { toolbarContent(visible) }
                .toolbarVisibility(isSelecting ? .hidden : .automatic, for: .tabBar)
                .refreshable { await store.refresh() }
                .navigationDestination(for: LibraryRoute.self, destination: destination)
                .disabled(isBusy)
                .overlay { if isBusy { ProgressView().controlSize(.large) } }
        }
        .task { await store.load() }
        .onAppear { actions.onCharacterRemoved = { selected.remove($0) } }
        .confirmationDialog(
            "Delete \(selected.count) \(selected.count == 1 ? "character" : "characters")?",
            isPresented: $showDeleteDialog, titleVisibility: .visible
        ) {
            Button("Delete characters and chats", role: .destructive) { deleteSelected(deleteChats: true) }
            Button("Delete characters, keep chats", role: .destructive) { deleteSelected(deleteChats: false) }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.errorMessage ?? "")
        }
        .characterActionHost(actions)
    }

    @ViewBuilder
    private func destination(_ route: LibraryRoute) -> some View {
        switch route {
        case .profile(let character):
            CharacterProfileView(character: store.character(avatar: character.avatar) ?? character)
        case .chat(let character):
            ChatView(character: character, chat: nil)
        case .edit(let character):
            CharacterEditorView(mode: .edit(character))
        case .create:
            CharacterEditorView(mode: .create)
        case .tagManager:
            TagManagerView()
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private func toolbarContent(_ visible: [STCharacter]) -> some ToolbarContent {
        if isSelecting {
            ToolbarItem(placement: .topBarLeading) {
                let allSelected = !visible.isEmpty && visible.allSatisfy { selected.contains($0.id) }
                Button(allSelected ? "Select none" : "Select all") {
                    if allSelected { selected.subtract(visible.map(\.id)) } else { selected.formUnion(visible.map(\.id)) }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Done") { endSelection() }.fontWeight(.semibold)
            }
            selectionToolbar
        } else {
            ToolbarItem(placement: .topBarLeading) {
                Button("Select") { isSelecting = true }
                    .disabled(store.characters.isEmpty)
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    layoutRaw = (layout == .list ? LibraryLayout.grid : .list).rawValue
                } label: {
                    Label(layout == .list ? "Grid view" : "List view",
                          systemImage: layout == .list ? "square.grid.2x2" : "list.bullet")
                }
                sortMenu
                addMenu
            }
        }
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sort by", selection: $sortRaw) {
                ForEach(CharacterSortOption.allCases) { option in
                    Text(option.title).tag(option.rawValue)
                }
            }
            Divider()
            Toggle("Favorites first", isOn: $favoritesFirst)
            Toggle("Match all included tags", isOn: $matchAllTags)
        } label: {
            Label("Sort", systemImage: "arrow.up.arrow.down")
        }
    }

    private var addMenu: some View {
        Menu {
            Button { path.append(.create) } label: { Label("Create character", systemImage: "square.and.pencil") }
            Button { actions.presentImport() } label: { Label("Import", systemImage: "square.and.arrow.down") }
            Button { path.append(.tagManager) } label: { Label("Manage tags", systemImage: "tag") }
        } label: {
            Label("Add", systemImage: "plus")
        }
    }
}
