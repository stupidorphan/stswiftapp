import SwiftUI
import Observation

/// Where the profile pushes a chat: the latest, a specific one, or a new one.
struct CharacterChatRoute: Hashable, Identifiable {
    let character: STCharacter
    var chat: STChat?
    var newChatGreeting: Int?
    var id: String { "\(character.avatar)|\(chat?.fileName ?? "-")|\(newChatGreeting.map(String.init) ?? "-")" }
}

/// One character's chats, shared by the profile section and the full list.
@Observable
final class CharacterChatsModel {
    private let viewModel: ChatViewModel
    var renameTarget: STConversationInfo?
    var renameText = ""
    var deleteTarget: STConversationInfo?
    private(set) var hasLoaded = false

    init(character: STCharacter) {
        viewModel = ChatViewModel(character: character, chat: nil)
    }

    var conversations: [STConversationInfo] {
        CharacterProfileInfo.sortedNewestFirst(viewModel.conversations)
    }
    var errorMessage: String? {
        get { viewModel.errorMessage }
        set { viewModel.errorMessage = newValue }
    }

    func setCharacter(_ character: STCharacter) {
        guard viewModel.character.avatar != character.avatar else { return }
        viewModel.character = character
        viewModel.conversations = []
        hasLoaded = false
    }

    func load() async {
        await viewModel.fetchConversations()
        hasLoaded = true
    }

    func beginRename(_ info: STConversationInfo) {
        renameText = info.fileName
        renameTarget = info
    }

    func commitRename() async {
        guard let info = renameTarget else { return }
        renameTarget = nil
        await viewModel.renameConversation(info, to: renameText)
    }

    func commitDelete() async {
        guard let info = deleteTarget else { return }
        deleteTarget = nil
        await viewModel.deleteConversation(info)
    }
}

// MARK: - Row

struct ProfileConversationRow: View {
    let info: STConversationInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(info.fileName)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
            if let preview = info.previewMessage, !preview.isEmpty {
                Text(preview)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            HStack(spacing: 6) {
                Text(CharacterProfileInfo.messageCountText(info.messageCount))
                if let date = info.lastMessageDate {
                    Text("·")
                    Text(CharacterProfileInfo.relativeText(date))
                }
                if !info.fileSize.isEmpty {
                    Text("·")
                    Text(info.fileSize)
                }
            }
            .font(.caption)
            .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

// MARK: - Rename and delete

private struct CharacterChatActionsModifier: ViewModifier {
    @Bindable var model: CharacterChatsModel

    func body(content: Content) -> some View {
        content
            .alert("Rename chat", isPresented: Binding(
                get: { model.renameTarget != nil },
                set: { if !$0 { model.renameTarget = nil } }
            )) {
                TextField("Chat name", text: $model.renameText)
                Button("Cancel", role: .cancel) { model.renameTarget = nil }
                Button("Rename") { Task { await model.commitRename() } }
            }
            .confirmationDialog(
                "Delete this chat?",
                isPresented: Binding(
                    get: { model.deleteTarget != nil },
                    set: { if !$0 { model.deleteTarget = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Delete chat", role: .destructive) { Task { await model.commitDelete() } }
                Button("Cancel", role: .cancel) { model.deleteTarget = nil }
            } message: {
                Text("\(model.deleteTarget?.fileName ?? "This chat") will be removed from the server.")
            }
            .alert("Chat error", isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(model.errorMessage ?? "")
            }
    }
}

extension View {
    func characterChatActions(_ model: CharacterChatsModel) -> some View {
        modifier(CharacterChatActionsModifier(model: model))
    }
}

/// A chat row with its tap target and swipe actions, usable inside a `List`.
struct CharacterChatListRow: View {
    let info: STConversationInfo
    let model: CharacterChatsModel
    let open: (STConversationInfo) -> Void

    var body: some View {
        Button { open(info) } label: { ProfileConversationRow(info: info) }
            .buttonStyle(.plain)
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button(role: .destructive) { model.deleteTarget = info } label: {
                    Label("Delete", systemImage: "trash")
                }
                Button { model.beginRename(info) } label: {
                    Label("Rename", systemImage: "pencil")
                }
                .tint(.orange)
            }
    }
}

// MARK: - Full list

/// Every chat for a character, newest first.
struct CharacterChatListView: View {
    let character: STCharacter
    let model: CharacterChatsModel
    @State private var route: CharacterChatRoute?

    var body: some View {
        List {
            if model.conversations.isEmpty {
                ContentUnavailableView(
                    model.hasLoaded ? "No chats yet" : "Loading chats",
                    systemImage: "bubble.left.and.bubble.right"
                )
                .listRowBackground(Color.clear)
            } else {
                ForEach(model.conversations) { info in
                    CharacterChatListRow(info: info, model: model) { info in
                        route = CharacterChatRoute(
                            character: character,
                            chat: CharacterProfileInfo.chat(for: info, avatar: character.avatar)
                        )
                    }
                }
            }
        }
        .navigationTitle("Chats")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $route) { r in
            ChatView(character: r.character, chat: r.chat, newChatGreeting: r.newChatGreeting)
        }
        .characterChatActions(model)
        .refreshable { await model.load() }
        .task { await model.load() }
    }
}
