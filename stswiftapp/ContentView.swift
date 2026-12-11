import SwiftUI
import Observation
import UniformTypeIdentifiers
import OSLog


struct ContentView: View {
    @Environment(STAppViewModel.self) private var appViewModel

    var body: some View {
        Group {
            if appViewModel.isConnected {
                MainTabView()
            } else {
                ServerSettingsView()
            }
        }
        .animation(.default, value: appViewModel.isConnected)
    }
}

struct MainTabView: View {
    @Environment(STAppViewModel.self) private var appViewModel
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeView()
                .tabItem { Label("Chats", systemImage: "bubble.left.and.bubble.right") }
                .tag(0)

            CharacterLibraryView()
                .tabItem { Label("Characters", systemImage: "person.crop.rectangle.stack") }
                .tag(1)

            GroupListView()
                .tabItem { Label("Groups", systemImage: "person.3") }
                .tag(2)

            SettingsView()
                .tabItem { Label("Settings", systemImage: "gear") }
                .tag(3)
        }
    }
}

// MARK: - Home View (characters as chat list)

@Observable
final class HomeViewModel {
    var characters: [STCharacter] = []
    var chats: [STChat] = []
    var isLoading = false
    var isRefreshing = false
    var errorMessage: String?

    private let client = STAPIClient.shared
    func homeLog(_ msg: String) { Logger(subsystem: "com.stswiftapp", category: "Home").log("\(msg)") }

    func loadAll() async {
        isLoading = true
        errorMessage = nil

        // Load from cache first for instant display
        if let cached: [STCharacter] = STDataCache.read("characters", as: [STCharacter].self) {
            characters = cached
            homeLog("Loaded \(cached.count) characters from cache")
        }
        if let cached: [STChat] = STDataCache.read("chats", as: [STChat].self) {
            chats = cached
            homeLog("Loaded \(cached.count) chats from cache")
        }

        // Then refresh from server in background
        await refreshFromServer()
        isLoading = false
    }

    func refreshFromServer() async {
        isRefreshing = true
        do {
            async let chars: [STCharacter] = client.postArray("/api/characters/all", body: EmptyBody())
            // Enough chat files that every character's latest chat is included.
            let body: [String: String] = ["metadata": "true", "max": "1000"]
            async let recentChats: [STChat] = client.postArray("/api/chats/recent", body: body)

            let (loadedChars, loadedChats) = try await (chars, recentChats)
            characters = loadedChars
            chats = loadedChats
            // Cache for next launch
            STDataCache.write("characters", value: loadedChars)
            STDataCache.write("chats", value: loadedChats)
            homeLog("Loaded \(loadedChars.count) characters, \(loadedChats.count) chats")
        } catch {
            errorMessage = characters.isEmpty ? error.localizedDescription : nil
            Logger(subsystem: "com.stswiftapp", category: "Home").error("refresh failed: \(error.localizedDescription)")
        }
        isRefreshing = false
    }

    /// Characters sorted by most recent chat activity
    var sortedCharacters: [STCharacter] { Self.sorted(characters, by: chats) }

    /// Like iMessage, the list shows only characters you have chatted with, newest first.
    var conversations: [STCharacter] {
        sortedCharacters.filter { recentChat(for: $0) != nil || ($0.dateLastChat ?? 0) > 0 }
    }

    /// Conversations whose character name or last message contains `query`.
    func conversations(matching query: String) -> [STCharacter] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return conversations }
        return conversations.filter { character in
            character.name.localizedStandardContains(query)
                || (recentChat(for: character)?.mes ?? "").localizedStandardContains(query)
        }
    }

    /// Most recent chat for a given character
    func recentChat(for character: STCharacter) -> STChat? { Self.recentChat(for: character, in: chats) }

    /// Names shared by more than one character, so their rows can show which card they are.
    var duplicateNames: Set<String> {
        Set(Dictionary(grouping: characters, by: \.name).filter { $0.value.count > 1 }.keys)
    }

    /// Whether a chat belongs to a character. Chats name their character's card (avatar), so two
    /// characters with the same name keep their own chats; only chats without one fall back to the name.
    static func chat(_ chat: STChat, belongsTo character: STCharacter) -> Bool {
        guard chat.group == nil else { return false }
        if let avatar = chat.avatar, !avatar.isEmpty { return avatar == character.avatar }
        return chat.characterName == character.name
    }

    static func recentChat(for character: STCharacter, in chats: [STChat]) -> STChat? {
        let own = chats.filter { chat($0, belongsTo: character) }
        if let latest = own.max(by: { ($0.lastMes?.value ?? 0) < ($1.lastMes?.value ?? 0) }) {
            return latest
        }
        // Chats with no card or usable file name: match the character's name inside the file name.
        return chats.first { chat in
            guard chat.group == nil, chat.avatar?.isEmpty ?? true, chat.characterName == nil else { return false }
            let fn = chat.fileID ?? (chat.fileName as NSString).deletingPathExtension
            return fn.localizedCaseInsensitiveContains(character.name)
        }
    }

    static func sorted(_ characters: [STCharacter], by chats: [STChat]) -> [STCharacter] {
        func lastActivity(_ character: STCharacter) -> Double {
            recentChat(for: character, in: chats)?.lastMes?.value ?? character.dateLastChat ?? 0
        }
        let dates = Dictionary(characters.map { ($0.id, lastActivity($0)) }, uniquingKeysWith: max)
        return characters.sorted { (dates[$0.id] ?? 0) > (dates[$1.id] ?? 0) }
    }

    func deleteCharacter(_ character: STCharacter) async {
        do {
            // The server answers "OK" as plain text, so don't decode the response.
            try await STCharacterService.shared.delete(avatar: character.avatar, deleteChats: true)
            await loadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func importCharacter(from url: URL) async {
        let ext = url.pathExtension.lowercased()
        guard ext == "png" || ext == "json" else {
            errorMessage = "Unsupported file type: .\(ext)"
            return
        }
        guard url.startAccessingSecurityScopedResource() else {
            errorMessage = "Cannot access file"
            return
        }
        defer { url.stopAccessingSecurityScopedResource() }

        guard let fileData = try? Data(contentsOf: url) else {
            errorMessage = "Could not read file"
            return
        }

        do {
            _ = try await STCharacterService.shared.importFile(fileData, fileName: url.lastPathComponent, fileType: ext)
            await loadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct HomeView: View {
    @State private var viewModel = HomeViewModel()
    @State private var showFileImporter = false
    @State private var showCreateCharacter = false
    @State private var searchText = ""

    var body: some View {
        NavigationStack {
            Group {
                if viewModel.isLoading && viewModel.characters.isEmpty {
                    ProgressView("Loading...")
                } else if viewModel.conversations.isEmpty {
                    ContentUnavailableView(
                        "No Chats",
                        systemImage: "bubble.left.and.bubble.right",
                        description: Text("Start a chat from the Characters tab, or create or import a character with the compose button.")
                    )
                } else {
                    let duplicateNames = viewModel.duplicateNames
                    let results = viewModel.conversations(matching: searchText)
                    List {
                        ForEach(results) { character in
                            let chat = viewModel.recentChat(for: character)
                            NavigationLink {
                                ChatView(character: character, chat: chat)
                            } label: {
                                CharacterChatRow(
                                    character: character, chat: chat,
                                    showsCardName: duplicateNames.contains(character.name)
                                )
                            }
                            .navigationLinkIndicatorVisibility(.hidden)
                            .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    Task { await viewModel.deleteCharacter(character) }
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                    .refreshable { await viewModel.refreshFromServer() }
                    .overlay {
                        if results.isEmpty && !searchText.isEmpty {
                            ContentUnavailableView.search(text: searchText)
                        }
                    }
                }
            }
            .navigationTitle("Chats")
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search")
            .task { await viewModel.loadAll() }
            .alert("Error", isPresented: Binding(get: { viewModel.errorMessage != nil }, set: { if !$0 { viewModel.errorMessage = nil } })) {
                Button("OK") {}
            } message: { Text(viewModel.errorMessage ?? "") }
            .navigationDestination(isPresented: $showCreateCharacter) {
                CharacterEditorView(mode: .create)
            }
            .toolbar {
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 6) {
                        Text("Chats").font(.headline)
                        if viewModel.isRefreshing {
                            ProgressView()
                                .scaleEffect(0.7)
                        }
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            showCreateCharacter = true
                        } label: {
                            Label("Create Character", systemImage: "doc.badge.plus")
                        }
                        Button {
                            showFileImporter = true
                        } label: {
                            Label("Import from File", systemImage: "square.and.arrow.down")
                        }
                    } label: {
                        Image(systemName: "square.and.pencil")
                    }
                    .accessibilityLabel("New Character")
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.png, .json],
                allowsMultipleSelection: true
            ) { result in
                if case .success(let urls) = result {
                    for url in urls {
                        Task { await viewModel.importCharacter(from: url) }
                    }
                }
            }
        }
    }
}

/// A conversation row laid out like iMessage: avatar, bold name with the time and a chevron
/// on the right, and two lines of the last message as plain text.
struct CharacterChatRow: View {
    let character: STCharacter
    let chat: STChat?
    /// Show the card's file name next to the name, to tell apart characters that share a name.
    var showsCardName = false

    private var cardName: String? {
        guard showsCardName else { return nil }
        let base = (character.avatar as NSString).deletingPathExtension
        return base.isEmpty || base == character.name ? nil : base
    }

    private var lastActivity: Date? {
        if let date = chat?.lastMessageDate { return date }
        guard let ms = character.dateLastChat, ms > 0 else { return nil }
        return Date(timeIntervalSince1970: ms / 1000)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            STAuthAsyncImage(
                avatar: character.avatar,
                name: character.name,
                cornerRadius: 25,
                size: 50
            )
            .clipShape(Circle())

            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(character.name)
                        .font(.body.weight(.semibold))
                        .lineLimit(1)
                    if let cardName {
                        Text(cardName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    if let lastActivity {
                        Text(ChatListFormat.timestamp(lastActivity))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .layoutPriority(1)
                    }
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                Text(ChatListFormat.preview(chat?.mes ?? ""))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2, reservesSpace: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Text formatting for the chat list, following iMessage's conventions.
enum ChatListFormat {
    /// "9:41 AM" today, "Yesterday", the weekday within the last week, otherwise a short date.
    static func timestamp(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) {
            return date.formatted(date: .omitted, time: .shortened)
        }
        if isDay(date, daysBefore: 1, now: now, calendar: calendar) {
            return "Yesterday"
        }
        let startOfToday = calendar.startOfDay(for: now)
        if let weekAgo = calendar.date(byAdding: .day, value: -6, to: startOfToday), date >= weekAgo, date < now {
            return date.formatted(.dateTime.weekday(.wide))
        }
        return date.formatted(.dateTime.month(.defaultDigits).day().year(.twoDigits))
    }

    private static func isDay(_ date: Date, daysBefore: Int, now: Date, calendar: Calendar) -> Bool {
        guard let day = calendar.date(byAdding: .day, value: -daysBefore, to: now) else { return false }
        return calendar.isDate(date, inSameDayAs: day)
    }

    /// The last message as one plain line: HTML tags and markdown markers removed,
    /// line breaks and runs of spaces collapsed.
    static func preview(_ text: String) -> String {
        var s = text.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?m)^\s{0,3}(#{1,6}|>)\s*"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\*+|~~|`+|(?<!\w)__|__(?!\w)"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespaces)
    }
}

#Preview {
    ContentView()
        .environment(STAppViewModel())
}