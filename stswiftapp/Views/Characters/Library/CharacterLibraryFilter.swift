import Foundation

/// How the library list is ordered.
enum CharacterSortOption: String, CaseIterable, Identifiable {
    case nameAscending, nameDescending, newest, oldest, recentlyChatted, mostChatted

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nameAscending: "Name A–Z"
        case .nameDescending: "Name Z–A"
        case .newest: "Newest"
        case .oldest: "Oldest"
        case .recentlyChatted: "Recently chatted"
        case .mostChatted: "Most chatted"
        }
    }
}

/// Three-state library tag filter, like SillyTavern: off → include → exclude → off.
enum TagFilterState: Equatable {
    case include, exclude
}

/// The filters applied to the character library. Pure value type so it can be tested.
struct CharacterLibraryFilter: Equatable {
    var searchText = ""
    var favoritesOnly = false
    /// Show only characters without any library tag.
    var untaggedOnly = false
    /// Tags that are included or excluded; absent means off.
    var tagStates: [String: TagFilterState] = [:]
    /// When true an included-tag filter needs every included tag, otherwise any of them.
    var matchAllTags = false

    /// True when any filter besides the search text is set.
    var isActive: Bool {
        favoritesOnly || untaggedOnly || !tagStates.isEmpty
    }

    func state(of tagID: String) -> TagFilterState? { tagStates[tagID] }

    /// Cycle a tag: off → include → exclude → off.
    mutating func cycle(tag tagID: String) {
        switch tagStates[tagID] {
        case nil:
            tagStates[tagID] = .include
            untaggedOnly = false
        case .include?:
            tagStates[tagID] = .exclude
        case .exclude?:
            tagStates[tagID] = nil
        }
    }

    /// Toggle the "untagged" filter. It cannot be combined with included tags.
    mutating func toggleUntagged() {
        untaggedOnly.toggle()
        if untaggedOnly {
            tagStates = tagStates.filter { $0.value == .exclude }
        }
    }

    /// Clear every filter but keep the search text.
    mutating func clear() {
        favoritesOnly = false
        untaggedOnly = false
        tagStates = [:]
    }
}

enum CharacterLibraryQuery {
    /// Filter and sort characters. `tagMap` is avatar → library tag ids; ids not in `tags` are ignored.
    static func apply(
        to characters: [STCharacter],
        tags: [STTag],
        tagMap: [String: [String]],
        filter: CharacterLibraryFilter,
        sort: CharacterSortOption,
        favoritesFirst: Bool
    ) -> [STCharacter] {
        let tagsByID = Dictionary(tags.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func libraryTags(_ character: STCharacter) -> [STTag] {
            (tagMap[character.avatar] ?? []).compactMap { tagsByID[$0] }
        }

        let query = filter.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let included = Set(filter.tagStates.filter { $0.value == .include }.keys).intersection(tagsByID.keys)
        let excluded = Set(filter.tagStates.filter { $0.value == .exclude }.keys)

        let filtered = characters.filter { character in
            if filter.favoritesOnly && !character.fav { return false }
            let ownTags = libraryTags(character)
            let ownIDs = Set(ownTags.map(\.id))
            if filter.untaggedOnly && !ownIDs.isEmpty { return false }
            if !excluded.isEmpty && !ownIDs.isDisjoint(with: excluded) { return false }
            if !included.isEmpty {
                let ok = filter.matchAllTags ? included.isSubset(of: ownIDs) : !ownIDs.isDisjoint(with: included)
                if !ok { return false }
            }
            if !query.isEmpty {
                let fields = [character.name, character.creator, character.creatorNotes] + ownTags.map(\.name)
                if !fields.contains(where: { $0.localizedCaseInsensitiveContains(query) }) { return false }
            }
            return true
        }

        let sorted = filtered.sorted { a, b in
            switch sort {
            case .nameAscending: return nameOrder(a, b)
            case .nameDescending: return nameOrder(b, a)
            case .newest: return compare(a.dateAdded ?? 0, b.dateAdded ?? 0, descending: true, fallback: (a, b))
            case .oldest: return compare(a.dateAdded ?? 0, b.dateAdded ?? 0, descending: false, fallback: (a, b))
            case .recentlyChatted: return compare(a.dateLastChat ?? 0, b.dateLastChat ?? 0, descending: true, fallback: (a, b))
            case .mostChatted: return compare(Double(a.chatSize ?? 0), Double(b.chatSize ?? 0), descending: true, fallback: (a, b))
            }
        }

        guard favoritesFirst else { return sorted }
        return sorted.filter(\.fav) + sorted.filter { !$0.fav }
    }

    /// How many characters carry each library tag (only counting characters in the list).
    static func usageCounts(characters: [STCharacter], tagMap: [String: [String]]) -> [String: Int] {
        var counts: [String: Int] = [:]
        for character in characters {
            for id in Set(tagMap[character.avatar] ?? []) { counts[id, default: 0] += 1 }
        }
        return counts
    }

    /// Secondary line for a row: the first line of creator notes, else "by creator".
    static func subtitle(for character: STCharacter) -> String? {
        let firstLine = character.creatorNotes
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
        if let firstLine { return firstLine }
        let creator = character.creator.trimmingCharacters(in: .whitespacesAndNewlines)
        return creator.isEmpty ? nil : "by \(creator)"
    }

    private static func nameOrder(_ a: STCharacter, _ b: STCharacter) -> Bool {
        let result = a.name.localizedStandardCompare(b.name)
        if result != .orderedSame { return result == .orderedAscending }
        return a.avatar < b.avatar
    }

    private static func compare(
        _ x: Double, _ y: Double, descending: Bool, fallback: (STCharacter, STCharacter)
    ) -> Bool {
        if x != y { return descending ? x > y : x < y }
        return nameOrder(fallback.0, fallback.1)
    }
}
