import Foundation

/// Pure helpers for the profile page: stats formatting, token estimate and small
/// model conversions. Kept free of UI so they can be unit tested.
enum CharacterProfileInfo {
    /// SillyTavern's rough characters-per-token ratio.
    static let charactersPerToken = 3.35

    // MARK: Tokens

    /// Estimated tokens for a character count (characters / 3.35, rounded up).
    static func tokenEstimate(characterCount: Int) -> Int {
        guard characterCount > 0 else { return 0 }
        return Int((Double(characterCount) / charactersPerToken).rounded(.up))
    }

    /// Characters that are always in the prompt: description, personality, scenario,
    /// first message, example dialogue, main prompt and post-history instructions.
    static func permanentCharacterCount(_ draft: STCharacterDraft) -> Int {
        [draft.description, draft.personality, draft.scenario, draft.firstMes,
         draft.mesExample, draft.systemPrompt, draft.postHistoryInstructions]
            .reduce(0) { $0 + $1.count }
    }

    static func permanentTokens(_ draft: STCharacterDraft) -> Int {
        tokenEstimate(characterCount: permanentCharacterCount(draft))
    }

    static func tokenText(_ tokens: Int) -> String {
        "~" + tokens.formatted(.number) + (tokens == 1 ? " token" : " tokens")
    }

    // MARK: Sizes and dates

    /// "1.2 MB", or nil when the size is unknown.
    static func sizeText(_ bytes: Int?) -> String? {
        guard let bytes, bytes >= 0 else { return nil }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    /// Date from a millisecond timestamp, or nil when missing or not positive.
    static func date(fromMilliseconds ms: Double?) -> Date? {
        guard let ms, ms > 0 else { return nil }
        return Date(timeIntervalSince1970: ms / 1000)
    }

    static func dateText(fromMilliseconds ms: Double?) -> String? {
        date(fromMilliseconds: ms)?.formatted(date: .abbreviated, time: .shortened)
    }

    static func relativeText(_ date: Date, now: Date = Date()) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: now)
    }

    /// One "label, value" row for the stats section.
    struct StatRow: Hashable {
        let label: String
        let value: String
    }

    static func statRows(character: STCharacter, draft: STCharacterDraft) -> [StatRow] {
        var rows: [StatRow] = []
        if let added = dateText(fromMilliseconds: character.dateAdded) {
            rows.append(StatRow(label: "Date added", value: added))
        }
        rows.append(StatRow(
            label: "Last chat",
            value: dateText(fromMilliseconds: character.dateLastChat) ?? "Never"
        ))
        if let size = sizeText(character.chatSize) {
            rows.append(StatRow(label: "Total chat size", value: size))
        }
        if let size = sizeText(character.dataSize) {
            rows.append(StatRow(label: "Card size", value: size))
        }
        rows.append(StatRow(label: "Permanent tokens", value: tokenText(permanentTokens(draft))))
        return rows
    }

    // MARK: Greetings

    struct GreetingOption: Identifiable, Hashable {
        /// 0 = first message, 1… = alternate greetings.
        let index: Int
        let label: String
        let text: String
        var id: Int { index }
    }

    /// The first message followed by each alternate greeting, labeled for the picker.
    static func greetingOptions(_ draft: STCharacterDraft) -> [GreetingOption] {
        var options = [GreetingOption(index: 0, label: "First message", text: draft.firstMes)]
        for (i, text) in draft.alternateGreetings.enumerated() {
            options.append(GreetingOption(index: i + 1, label: "Greeting \(i + 2)", text: text))
        }
        return options
    }

    /// Whether "New chat" should ask which greeting to open with.
    static func hasAlternateGreetings(_ draft: STCharacterDraft) -> Bool {
        draft.alternateGreetings.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    // MARK: Chats

    /// "depth 4 · system"
    static func depthPromptText(depth: Int, role: String) -> String {
        "depth \(depth) · \(role)"
    }

    /// The conversation as an `STChat`, the way `ChatView` opens a specific chat.
    static func chat(for info: STConversationInfo, avatar: String) -> STChat {
        STChat(
            fileName: info.fileName + ".jsonl", fileID: info.fileName, fileSize: info.fileSize,
            avatar: avatar, group: nil, mes: info.previewMessage, lastMes: info.lastMes,
            chatItems: info.messageCount, chatMetadata: nil
        )
    }

    /// Newest first; conversations without a date go last.
    static func sortedNewestFirst(_ list: [STConversationInfo]) -> [STConversationInfo] {
        list.sorted { ($0.lastMes?.value ?? 0) > ($1.lastMes?.value ?? 0) }
    }

    static func messageCountText(_ count: Int) -> String {
        count == 1 ? "1 message" : "\(count) messages"
    }

    // MARK: Model conversions

    /// A draft built from the list model, shown until the full card loads.
    static func draft(from c: STCharacter) -> STCharacterDraft {
        STCharacterDraft(
            name: c.name, description: c.description, personality: c.personality,
            scenario: c.scenario, firstMes: c.firstMes, mesExample: c.mesExample,
            creatorNotes: c.creatorNotes, systemPrompt: c.systemPrompt,
            postHistoryInstructions: c.postHistoryInstructions,
            alternateGreetings: c.alternateGreetings, tags: c.tags, creator: c.creator,
            characterVersion: c.characterVersion, talkativeness: c.talkativeness, fav: c.fav
        )
    }

    /// `base` with its text fields replaced by the full card's values.
    static func character(_ base: STCharacter, applying d: STCharacterDraft) -> STCharacter {
        STCharacter(
            name: d.name.isEmpty ? base.name : d.name,
            description: d.description, personality: d.personality, scenario: d.scenario,
            firstMes: d.firstMes, mesExample: d.mesExample, creatorNotes: d.creatorNotes,
            systemPrompt: d.systemPrompt, postHistoryInstructions: d.postHistoryInstructions,
            alternateGreetings: d.alternateGreetings, tags: d.tags, creator: d.creator,
            characterVersion: d.characterVersion, talkativeness: d.talkativeness, fav: base.fav,
            createDate: base.createDate, avatar: base.avatar,
            dateAdded: base.dateAdded, dateLastChat: base.dateLastChat,
            chatSize: base.chatSize, dataSize: base.dataSize,
            spec: base.spec, specVersion: base.specVersion
        )
    }

    /// After a rename, the avatar that replaced `old`: same card creation date, newest first.
    /// Returns nil when nothing matches (the character was deleted).
    static func renamedAvatar(from old: STCharacter, in characters: [STCharacter]) -> String? {
        guard let created = old.createDate, !created.isEmpty else { return nil }
        return characters
            .filter { $0.avatar != old.avatar && $0.createDate == created }
            .max { ($0.dateAdded ?? 0) < ($1.dateAdded ?? 0) }?
            .avatar
    }
}
