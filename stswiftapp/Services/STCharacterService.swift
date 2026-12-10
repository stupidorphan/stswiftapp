import Foundation

// MARK: - Full character card

/// A character as returned by `/api/characters/get`: the whole card, including
/// `json_data` (the raw card stored in the PNG), which edits must send back so
/// SillyTavern keeps fields the app doesn't know about.
struct STCharacterCard: Hashable {
    let raw: [String: JSONValue]

    var avatar: String { raw["avatar"]?.stringValue ?? "" }
    var jsonData: String? { raw["json_data"]?.stringValue }
    /// The card's V2 `data` object (empty for V1-only cards).
    var data: [String: JSONValue] { raw["data"]?.objectValue ?? [:] }
    var extensions: [String: JSONValue] { data["extensions"]?.objectValue ?? [:] }
    /// The chat file the character opens by default.
    var activeChat: String? { raw["chat"]?.stringValue }
    var createDate: String? { raw["create_date"]?.stringValue }

    /// The summary model used by lists.
    var character: STCharacter? {
        try? JSONDecoder().decode(STCharacter.self, from: JSONEncoder().encode(JSONValue.object(raw)))
    }

    /// Editable values, read from V2 `data` first, then the V1 top-level fields.
    var draft: STCharacterDraft {
        func str(_ v2: String, _ v1: String? = nil) -> String {
            data[v2]?.stringValue ?? raw[v1 ?? v2]?.stringValue ?? ""
        }
        let depth = extensions["depth_prompt"]?.objectValue ?? [:]
        let talk: Double = {
            switch extensions["talkativeness"] ?? raw["talkativeness"] {
            case .double(let d)?: return d
            case .int(let i)?: return Double(i)
            case .string(let s)?: return Double(s) ?? 0.5
            default: return 0.5
            }
        }()
        let fav: Bool = {
            switch extensions["fav"] ?? raw["fav"] {
            case .bool(let b)?: return b
            case .string(let s)?: return s == "true"
            default: return false
            }
        }()
        return STCharacterDraft(
            name: str("name"),
            description: str("description"),
            personality: str("personality"),
            scenario: str("scenario"),
            firstMes: str("first_mes"),
            mesExample: str("mes_example"),
            creatorNotes: data["creator_notes"]?.stringValue ?? raw["creatorcomment"]?.stringValue ?? "",
            systemPrompt: str("system_prompt"),
            postHistoryInstructions: str("post_history_instructions"),
            alternateGreetings: (data["alternate_greetings"]?.arrayValue ?? []).compactMap(\.stringValue),
            tags: ((data["tags"] ?? raw["tags"])?.arrayValue ?? []).compactMap(\.stringValue),
            creator: str("creator"),
            characterVersion: str("character_version"),
            talkativeness: talk,
            fav: fav,
            depthPrompt: depth["prompt"]?.stringValue ?? "",
            depthPromptDepth: depth["depth"]?.intValue ?? 4,
            depthPromptRole: depth["role"]?.stringValue ?? "system",
            world: extensions["world"]?.stringValue ?? ""
        )
    }
}

// MARK: - Editable fields

/// Every character field the app edits. Sent in full on create and edit, because
/// SillyTavern clears any text field that's left out.
struct STCharacterDraft: Hashable {
    var name = ""
    var description = ""
    var personality = ""
    var scenario = ""
    var firstMes = ""
    var mesExample = ""
    var creatorNotes = ""
    var systemPrompt = ""
    var postHistoryInstructions = ""
    var alternateGreetings: [String] = []
    /// The card's own tags (stored in the PNG). Library tags used for filtering are
    /// separate: see `CharacterLibraryStore`.
    var tags: [String] = []
    var creator = ""
    var characterVersion = ""
    var talkativeness = 0.5
    var fav = false
    /// Character's Note (`data.extensions.depth_prompt`).
    var depthPrompt = ""
    var depthPromptDepth = 4
    /// "system", "user" or "assistant".
    var depthPromptRole = "system"
    /// Linked lorebook (World Info file name), or empty.
    var world = ""

    /// Request fields shared by `/api/characters/create` and `/edit`.
    fileprivate var requestFields: [String: JSONValue] {
        [
            "ch_name": .string(name),
            "description": .string(description),
            "personality": .string(personality),
            "scenario": .string(scenario),
            "first_mes": .string(firstMes),
            "mes_example": .string(mesExample),
            "creator_notes": .string(creatorNotes),
            "system_prompt": .string(systemPrompt),
            "post_history_instructions": .string(postHistoryInstructions),
            "alternate_greetings": .array(alternateGreetings.filter { !$0.isEmpty }.map(JSONValue.string)),
            "tags": .array(tags.map(JSONValue.string)),
            "creator": .string(creator),
            "character_version": .string(characterVersion),
            "talkativeness": .double(talkativeness),
            // SillyTavern checks `fav == 'true'`, so this must be a string.
            "fav": .string(fav ? "true" : "false"),
            "depth_prompt_prompt": .string(depthPrompt),
            "depth_prompt_depth": .int(Int64(depthPromptDepth)),
            "depth_prompt_role": .string(depthPromptRole),
            "world": .string(world),
        ]
    }
}

/// Square crop of an uploaded avatar, in the source image's pixels.
struct STAvatarCrop: Hashable {
    var x: Int, y: Int, width: Int, height: Int
    /// Resize to SillyTavern's standard avatar size after cropping.
    var wantResize = true

    fileprivate var queryItem: String {
        let json = #"{"x":\#(x),"y":\#(y),"width":\#(width),"height":\#(height),"want_resize":\#(wantResize)}"#
        return "crop=" + (json.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
    }
}

/// A file downloaded through `/api/content/importURL`.
struct STImportedFile {
    let data: Data
    let fileName: String
    /// SillyTavern's `file_type` for `/api/characters/import`: png, json, charx, yaml, yml or byaf.
    let fileType: String
    /// "character" or "lorebook".
    let contentKind: String
}

// MARK: - Service

/// Every SillyTavern character endpoint. Stateless: `CharacterLibraryStore` keeps
/// the list in sync after changes.
struct STCharacterService {
    static let shared = STCharacterService()
    private var client: STAPIClient { .shared }

    enum ServiceError: LocalizedError {
        case server(String)
        var errorDescription: String? {
            switch self { case .server(let m): return m }
        }
    }

    // MARK: Read

    /// All characters. May be shallow (no description etc.) when the server has
    /// `performance.lazyLoadCharacters` on; use `fetchCard` for the full card.
    func fetchAll() async throws -> [STCharacter] {
        try await client.postArray("/api/characters/all", body: EmptyBody())
    }

    func fetchCard(avatar: String) async throws -> STCharacterCard {
        let raw: [String: JSONValue] = try await client.post("/api/characters/get", body: ["avatar_url": avatar])
        return STCharacterCard(raw: raw)
    }

    // MARK: Create / edit

    /// Create a character and return its avatar file name (e.g. "Alice.png").
    func create(_ draft: STCharacterDraft, avatarImage: Data? = nil, crop: STAvatarCrop? = nil) async throws -> String {
        let data = try await client.postRawData("/api/characters/create", rawBody: try encode(draft.requestFields))
        let avatar = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard avatar.lowercased().hasSuffix(".png") else { throw ServiceError.server("Create failed: \(avatar)") }
        if let avatarImage {
            try await updateAvatar(avatar: avatar, image: avatarImage, crop: crop)
        }
        return avatar
    }

    /// Save edits to an existing character. Keeps every field of the stored card that
    /// the draft doesn't cover. Doesn't rename the file: call `rename` for that.
    func edit(_ card: STCharacterCard, with draft: STCharacterDraft) async throws {
        var fields = draft.requestFields
        fields["avatar_url"] = .string(card.avatar)
        if let json = card.jsonData { fields["json_data"] = .string(json) }
        // Omitting these makes SillyTavern drop them from the card.
        if let chat = card.activeChat { fields["chat"] = .string(chat) }
        if let date = card.createDate { fields["create_date"] = .string(date) }
        _ = try await client.postRawData("/api/characters/edit", rawBody: try encode(fields))
    }

    /// Replace the avatar image, keeping the card data.
    func updateAvatar(avatar: String, image: Data, crop: STAvatarCrop? = nil) async throws {
        var form = STMultipartForm()
        form.addField("avatar_url", avatar)
        form.addFile("avatar", fileName: "avatar.png", mimeType: Self.mimeType(for: image), data: image)
        form.finish()
        let path = "/api/characters/edit-avatar" + (crop.map { "?" + $0.queryItem } ?? "")
        _ = try await client.postForm(path, form: form)
        STAvatarRevisions.shared.bump(avatar)
    }

    /// Set one top-level card field (and its `data.` twin), e.g. "chat".
    func editAttribute(_ card: STCharacterCard, field: String, value: JSONValue) async throws {
        let body: [String: JSONValue] = [
            "avatar_url": .string(card.avatar),
            "ch_name": .string(card.draft.name),
            "field": .string(field),
            "value": value,
        ]
        _ = try await client.postRawData("/api/characters/edit-attribute", rawBody: try encode(body))
    }

    /// Deep-merge `patch` into the stored card.
    func mergeAttributes(avatar: String, patch: [String: JSONValue]) async throws {
        var body = patch
        body["avatar"] = .string(avatar)
        _ = try await client.postRawData("/api/characters/merge-attributes", rawBody: try encode(body))
    }

    func setFavorite(avatar: String, _ fav: Bool) async throws {
        try await mergeAttributes(avatar: avatar, patch: [
            "fav": .bool(fav),
            "data": .object(["extensions": .object(["fav": .bool(fav)])]),
        ])
    }

    // MARK: Manage

    func delete(avatar: String, deleteChats: Bool) async throws {
        _ = try await client.postRawData("/api/characters/delete", rawBody: try encode([
            "avatar_url": .string(avatar), "delete_chats": .bool(deleteChats),
        ]))
        STAvatarRevisions.shared.bump(avatar)
    }

    /// Rename the character and its file. Returns the new avatar file name. Chats are
    /// copied to the new name's folder.
    func rename(avatar: String, to newName: String) async throws -> String {
        struct R: Decodable { let avatar: String }
        let r: R = try await client.post("/api/characters/rename", body: ["avatar_url": avatar, "new_name": newName])
        return r.avatar
    }

    /// Copy the character (not its chats). Returns the new avatar file name.
    func duplicate(avatar: String) async throws -> String {
        struct R: Decodable { let path: String?; let error: Bool? }
        let r: R = try await client.post("/api/characters/duplicate", body: ["avatar_url": avatar])
        guard let path = r.path, r.error != true else { throw ServiceError.server("Duplicate failed") }
        return path
    }

    // MARK: Import / export

    /// Import a character file. Returns the new avatar file name.
    /// - Parameter preservedName: an existing avatar file name to replace (re-import).
    func importFile(_ data: Data, fileName: String, fileType: String, preservedName: String? = nil) async throws -> String {
        var form = STMultipartForm()
        form.addField("file_type", fileType)
        if let preservedName { form.addField("preserved_name", preservedName) }
        form.addFile("avatar", fileName: fileName, mimeType: Self.mimeType(forFileType: fileType), data: data)
        form.finish()
        let response = try await client.postForm("/api/characters/import", form: form)
        struct R: Decodable { let file_name: String?; let error: Bool? }
        let r = try JSONDecoder().decode(R.self, from: response)
        guard let name = r.file_name, r.error != true else {
            throw ServiceError.server("SillyTavern couldn't import \(fileName). Check that it's a character card.")
        }
        if let preservedName { STAvatarRevisions.shared.bump(preservedName) }
        return name.lowercased().hasSuffix(".png") ? name : name + ".png"
    }

    /// Download a character or lorebook from a supported site (Chub, JanitorAI,
    /// Pygmalion, RisuRealm, AICharacterCards, Perchance) or a whitelisted URL.
    func download(fromURL url: String) async throws -> STImportedFile {
        let (data, response) = try await client.postForResponse("/api/content/importURL", body: ["url": url])
        let disposition = response.value(forHTTPHeaderField: "Content-Disposition") ?? ""
        var fileName = "import"
        if let range = disposition.range(of: "filename=\"") {
            let rest = disposition[range.upperBound...]
            fileName = String(rest.prefix { $0 != "\"" }).removingPercentEncoding ?? fileName
        }
        let contentType = response.value(forHTTPHeaderField: "Content-Type") ?? ""
        let ext = (fileName as NSString).pathExtension.lowercased()
        let fileType: String
        if !ext.isEmpty { fileType = ext }
        else if contentType.contains("png") { fileType = "png" }
        else if contentType.contains("json") { fileType = "json" }
        else { fileType = "png" }
        return STImportedFile(
            data: data, fileName: fileName, fileType: fileType,
            contentKind: response.value(forHTTPHeaderField: "X-Custom-Content-Type") ?? "character"
        )
    }

    /// Export as "png" (card embedded in the image) or "json" (V2 card).
    func export(avatar: String, format: String) async throws -> Data {
        try await client.postRaw("/api/characters/export", body: ["format": format, "avatar_url": avatar])
    }

    // MARK: Helpers

    private func encode(_ object: [String: JSONValue]) throws -> Data {
        try JSONEncoder().encode(JSONValue.object(object))
    }

    static func mimeType(for image: Data) -> String {
        if image.starts(with: [0xFF, 0xD8, 0xFF]) { return "image/jpeg" }
        if image.starts(with: [0x52, 0x49, 0x46, 0x46]) { return "image/webp" }
        if image.starts(with: [0x47, 0x49, 0x46]) { return "image/gif" }
        return "image/png"
    }

    static func mimeType(forFileType type: String) -> String {
        switch type {
        case "png": return "image/png"
        case "json": return "application/json"
        case "yaml", "yml": return "application/x-yaml"
        default: return "application/octet-stream"
        }
    }
}
