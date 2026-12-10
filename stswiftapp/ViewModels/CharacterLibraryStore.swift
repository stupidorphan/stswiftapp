import Foundation
import Observation
import OSLog

/// A SillyTavern library tag (stored in settings.json under `tags`). Tags are
/// assigned to characters through `tag_map` (avatar file name → tag ids).
struct STTag: Identifiable, Hashable {
    let id: String
    var name: String
    /// CSS color for the tag background, or empty for the default.
    var color: String
    /// CSS color for the tag text, or empty for the default.
    var color2: String

    init(id: String, name: String, color: String = "", color2: String = "") {
        self.id = id; self.name = name; self.color = color; self.color2 = color2
    }

    init?(json: [String: Any]) {
        guard let id = json["id"] as? String, let name = json["name"] as? String else { return nil }
        self.init(id: id, name: name, color: json["color"] as? String ?? "", color2: json["color2"] as? String ?? "")
    }
}

/// Shared state for the Characters tab: the character list plus library tags.
/// Every view that changes a character should go through here so the list stays current.
@MainActor
@Observable
final class CharacterLibraryStore {
    static let shared = CharacterLibraryStore()

    private(set) var characters: [STCharacter] = []
    private(set) var tags: [STTag] = []
    /// Avatar file name → tag ids.
    private(set) var tagMap: [String: [String]] = [:]
    private(set) var isLoading = false
    var errorMessage: String?

    private let service = STCharacterService.shared
    private let logger = Logger(subsystem: "com.stswiftapp", category: "CharacterLibrary")
    private static let cacheKey = "characters"

    // MARK: Loading

    /// Show cached characters at once, then refresh from the server.
    func load() async {
        if characters.isEmpty, let cached = STDataCache.read(Self.cacheKey, as: [STCharacter].self) {
            characters = cached
        }
        await refresh()
    }

    func refresh() async {
        isLoading = true
        defer { isLoading = false }
        do {
            async let chars = service.fetchAll()
            async let settings = SettingsStore.shared.fetchServerSettings().settings
            let (loaded, s) = try await (chars, settings)
            characters = loaded
            applyTags(from: s)
            STDataCache.write(Self.cacheKey, value: loaded)
            errorMessage = nil
        } catch {
            logger.error("Refresh failed: \(error.localizedDescription)")
            errorMessage = error.localizedDescription
        }
    }

    func character(avatar: String) -> STCharacter? {
        characters.first { $0.avatar == avatar }
    }

    // MARK: Character changes

    func setFavorite(_ character: STCharacter, _ fav: Bool) async throws {
        try await service.setFavorite(avatar: character.avatar, fav)
        await refresh()
    }

    func delete(_ character: STCharacter, deleteChats: Bool) async throws {
        try await service.delete(avatar: character.avatar, deleteChats: deleteChats)
        characters.removeAll { $0.avatar == character.avatar }
        try await updateTagSettings { _, map in map[character.avatar] = nil }
        await refresh()
    }

    /// Rename a character and its file, moving its library tags to the new file name.
    /// Returns the new avatar file name.
    @discardableResult
    func rename(_ character: STCharacter, to newName: String) async throws -> String {
        let newAvatar = try await service.rename(avatar: character.avatar, to: newName)
        try await updateTagSettings { _, map in
            if let ids = map.removeValue(forKey: character.avatar) { map[newAvatar] = ids }
        }
        await refresh()
        return newAvatar
    }

    /// Duplicate a character, copying its library tags. Returns the new avatar file name.
    @discardableResult
    func duplicate(_ character: STCharacter) async throws -> String {
        let newAvatar = try await service.duplicate(avatar: character.avatar)
        if let ids = tagMap[character.avatar], !ids.isEmpty {
            try await updateTagSettings { _, map in map[newAvatar] = ids }
        }
        await refresh()
        return newAvatar
    }

    // MARK: Tags

    func tags(for character: STCharacter) -> [STTag] {
        let ids = tagMap[character.avatar] ?? []
        return ids.compactMap { id in tags.first { $0.id == id } }
    }

    @discardableResult
    func createTag(name: String, color: String = "", color2: String = "") async throws -> STTag {
        let tag = STTag(id: UUID().uuidString.lowercased(), name: name, color: color, color2: color2)
        try await updateTagSettings { tags, _ in
            tags.append([
                "id": tag.id, "name": tag.name, "color": tag.color, "color2": tag.color2,
                "folder_type": "NONE", "sort_order": tags.count,
                "create_date": Int(Date().timeIntervalSince1970 * 1000),
            ])
        }
        return tag
    }

    /// Save a tag's name and colors, keeping its other stored fields.
    func updateTag(_ tag: STTag) async throws {
        try await updateTagSettings { tags, _ in
            guard let i = tags.firstIndex(where: { $0["id"] as? String == tag.id }) else { return }
            tags[i]["name"] = tag.name
            tags[i]["color"] = tag.color
            tags[i]["color2"] = tag.color2
        }
    }

    /// Delete a tag and remove it from every character.
    func deleteTag(_ tag: STTag) async throws {
        try await updateTagSettings { tags, map in
            tags.removeAll { $0["id"] as? String == tag.id }
            for key in map.keys { map[key]?.removeAll { $0 == tag.id } }
        }
    }

    func setTags(_ tagIDs: [String], for avatar: String) async throws {
        try await updateTagSettings { _, map in map[avatar] = tagIDs }
    }

    func addTag(_ tagID: String, to avatars: [String]) async throws {
        try await updateTagSettings { _, map in
            for a in avatars where !(map[a] ?? []).contains(tagID) { map[a, default: []].append(tagID) }
        }
    }

    func removeTag(_ tagID: String, from avatars: [String]) async throws {
        try await updateTagSettings { _, map in
            for a in avatars { map[a]?.removeAll { $0 == tagID } }
        }
    }

    // MARK: Private

    private func applyTags(from settings: [String: Any]) {
        tags = (settings["tags"] as? [[String: Any]] ?? []).compactMap(STTag.init(json:))
        tagMap = (settings["tag_map"] as? [String: Any] ?? [:]).compactMapValues { $0 as? [String] }
    }

    /// Change `tags` / `tag_map` on top of the server's latest settings.
    private func updateTagSettings(_ change: @escaping (inout [[String: Any]], inout [String: [String]]) -> Void) async throws {
        let saved = try await SettingsStore.shared.updateServerSettings { settings in
            var tags = settings["tags"] as? [[String: Any]] ?? []
            var map = (settings["tag_map"] as? [String: Any] ?? [:]).compactMapValues { $0 as? [String] }
            change(&tags, &map)
            settings["tags"] = tags
            settings["tag_map"] = map
        }
        applyTags(from: saved)
    }
}
