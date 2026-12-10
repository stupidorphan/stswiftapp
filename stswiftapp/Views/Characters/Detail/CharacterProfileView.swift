import SwiftUI

/// A character's profile page: header, chat actions, chats, details and stats.
/// Pushed inside a NavigationStack.
struct CharacterProfileView: View {
    let character: STCharacter

    private let store = CharacterLibraryStore.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(STAppViewModel.self) private var appViewModel

    /// The current avatar file name; a rename or edit can change it.
    @State private var avatar: String
    @State private var card: STCharacterCard?
    @State private var loadError: String?
    @State private var chats: CharacterChatsModel
    @State private var coordinator = CharacterActionCoordinator()
    @State private var route: CharacterChatRoute?
    @State private var showGreetingPicker = false
    @State private var showAvatarViewer = false
    @State private var showEditor = false
    @State private var showAllChats = false

    private let visibleChatCount = 5

    init(character: STCharacter) {
        self.character = character
        _avatar = State(initialValue: character.avatar)
        _chats = State(initialValue: CharacterChatsModel(character: character))
    }

    // MARK: Current values

    /// Latest list entry for the tracked avatar, falling back to what we were given.
    private var listCharacter: STCharacter {
        store.character(avatar: avatar) ?? (avatar == character.avatar ? character : STCharacter.groupPlaceholder(name: character.name, avatar: avatar))
    }

    private var draft: STCharacterDraft {
        card?.draft ?? CharacterProfileInfo.draft(from: listCharacter)
    }

    /// The list entry with the full card's text fields applied.
    private var currentCharacter: STCharacter {
        guard let card, !card.avatar.isEmpty else { return listCharacter }
        return CharacterProfileInfo.character(listCharacter, applying: card.draft)
    }

    // MARK: Body

    var body: some View {
        let current = currentCharacter
        let draft = draft
        List {
            if let loadError { errorSection(loadError) }
            Section {
                CharacterProfileHeader(
                    character: current, draft: draft, libraryTags: store.tags(for: current),
                    onToggleFavorite: { toggleFavorite(current) },
                    onOpenAvatar: { showAvatarViewer = true }
                )
                .listRowBackground(Color.clear)
            }
            actionsSection(current, draft: draft)
            chatsSection(current)
            detailsSection(draft)
            Section("Stats") {
                CharacterStatsSection(rows: CharacterProfileInfo.statRows(character: current, draft: draft))
            }
        }
        .navigationTitle(current.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbarContent(current) }
        .navigationDestination(item: $route) { r in
            ChatView(character: r.character, chat: r.chat, newChatGreeting: r.newChatGreeting)
        }
        .navigationDestination(isPresented: $showEditor) {
            CharacterEditorView(mode: .edit(current), onSaved: { newAvatar in
                Task { await didSave(newAvatar: newAvatar) }
            })
        }
        .navigationDestination(isPresented: $showAllChats) {
            CharacterChatListView(character: current, model: chats)
        }
        .sheet(isPresented: $showGreetingPicker) {
            CharacterGreetingPicker(
                characterName: current.name, userName: appViewModel.activePersonaName,
                options: CharacterProfileInfo.greetingOptions(draft)
            ) { index in startNewChat(current, greeting: index) }
        }
        .fullScreenCover(isPresented: $showAvatarViewer) {
            CharacterAvatarViewer(avatar: avatar, name: current.name)
        }
        .characterChatActions(chats)
        .characterActionHost(coordinator)
        .refreshable { await reloadAll() }
        .task(id: avatar) {
            chats.setCharacter(listCharacter)
            await withTaskGroup(of: Void.self) { group in
                group.addTask { await loadCard() }
                group.addTask { await chats.load() }
            }
        }
        .onAppear { installRemovalHandler() }
    }

    // MARK: Sections

    private func errorSection(_ message: String) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Label("Couldn't load the full card", systemImage: "exclamationmark.triangle")
                    .font(.subheadline.weight(.semibold))
                Text(message).font(.footnote).foregroundStyle(.secondary)
                Button("Retry") { Task { await loadCard() } }
                    .buttonStyle(.bordered)
            }
        }
    }

    private func actionsSection(_ current: STCharacter, draft: STCharacterDraft) -> some View {
        Section {
            HStack(spacing: 12) {
                Button {
                    route = CharacterChatRoute(character: current, chat: nil, newChatGreeting: nil)
                } label: {
                    Label("Chat", systemImage: "bubble.left.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    if CharacterProfileInfo.hasAlternateGreetings(draft) {
                        showGreetingPicker = true
                    } else {
                        startNewChat(current, greeting: 0)
                    }
                } label: {
                    Label("New chat", systemImage: "square.and.pencil").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }
    }

    private func chatsSection(_ current: STCharacter) -> some View {
        let all = chats.conversations
        return Section {
            if all.isEmpty {
                Text(chats.hasLoaded ? "No chats yet" : "Loading chats…")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(all.prefix(visibleChatCount)) { info in
                    CharacterChatListRow(info: info, model: chats) { info in
                        route = CharacterChatRoute(
                            character: current,
                            chat: CharacterProfileInfo.chat(for: info, avatar: current.avatar)
                        )
                    }
                }
                if all.count > visibleChatCount {
                    Button("Show all chats (\(all.count))") { showAllChats = true }
                }
            }
        } header: {
            Text("Chats")
        }
    }

    @ViewBuilder private func detailsSection(_ draft: STCharacterDraft) -> some View {
        Section("Details") {
            CharacterDetailSections(
                draft: draft, characterName: draft.name.isEmpty ? character.name : draft.name,
                userName: appViewModel.activePersonaName
            )
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private func toolbarContent(_ current: STCharacter) -> some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button("Edit") { showEditor = true }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button { toggleFavorite(current) } label: {
                    Label(current.fav ? "Unfavorite" : "Favorite", systemImage: current.fav ? "star.slash" : "star")
                }
                CharacterActionsMenuContent(character: current, coordinator: coordinator)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityLabel("More")
        }
    }

    // MARK: Actions

    private func startNewChat(_ current: STCharacter, greeting: Int) {
        route = CharacterChatRoute(character: current, chat: nil, newChatGreeting: greeting)
    }

    private func toggleFavorite(_ current: STCharacter) {
        let newValue = !current.fav
        Task {
            do { try await store.setFavorite(current, newValue) }
            catch { loadError = "Couldn't update the favorite: \(error.localizedDescription)" }
        }
    }

    private func loadCard() async {
        let target = avatar
        do {
            let loaded = try await STCharacterService.shared.fetchCard(avatar: target)
            guard target == avatar else { return }
            card = loaded
            loadError = nil
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            guard target == avatar else { return }
            loadError = error.localizedDescription
        }
    }

    private func reloadAll() async {
        await store.refresh()
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await loadCard() }
            group.addTask { await chats.load() }
        }
    }

    /// After the editor saves: follow a changed avatar name and reload.
    private func didSave(newAvatar: String) async {
        await store.refresh()
        if !newAvatar.isEmpty, newAvatar != avatar {
            card = nil
            avatar = newAvatar   // the task(id:) reloads the card and chats
        } else {
            await loadCard()
        }
    }

    /// When this character is deleted, close the page; when renamed, follow the new file.
    private func installRemovalHandler() {
        coordinator.onCharacterRemoved = { [store] oldAvatar in
            Task { @MainActor in
                guard oldAvatar == avatar else { return }
                let old = currentCharacter
                await store.refresh()
                if store.character(avatar: oldAvatar) != nil { return }
                if let renamed = CharacterProfileInfo.renamedAvatar(from: old, in: store.characters) {
                    card = nil
                    avatar = renamed
                } else {
                    dismiss()
                }
            }
        }
    }
}
