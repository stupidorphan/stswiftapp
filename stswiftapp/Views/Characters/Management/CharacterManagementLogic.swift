import Foundation

/// Pure helpers for character export and import. Kept free of UI and networking so
/// they can be unit tested.
enum CharacterManagementLogic {
    /// Characters that can't appear in a file name on iOS or when shared to other systems.
    private static let illegalFileNameCharacters = CharacterSet(charactersIn: "/\\:*?\"<>|")
        .union(.controlCharacters)
        .union(.newlines)

    /// A safe temporary file name for an exported character, e.g. "Alice.png".
    /// `format` is "png" or "json" (without the dot).
    static func exportFileName(forCharacterNamed name: String, format: String) -> String {
        let cleaned = name.unicodeScalars
            .map { illegalFileNameCharacters.contains($0) ? "_" : String($0) }
            .joined()
            .trimmingCharacters(in: .whitespaces)
        // Leading and trailing dots would give hidden or oddly named files.
        var base = cleaned
        while base.hasPrefix(".") { base.removeFirst() }
        while base.hasSuffix(".") { base.removeLast() }
        base = base.trimmingCharacters(in: .whitespaces)
        if base.count > 100 { base = String(base.prefix(100)).trimmingCharacters(in: .whitespaces) }
        if base.isEmpty || base.allSatisfy({ $0 == "_" }) { base = "character" }
        return base + "." + format.lowercased()
    }

    // MARK: Import

    /// File extensions SillyTavern accepts for `/api/characters/import`.
    static let supportedFileTypes = ["png", "json", "charx", "yaml", "yml", "byaf"]

    /// SillyTavern's `file_type` for a file name (its lowercased extension), or nil if
    /// the extension isn't a supported character format.
    static func importFileType(forFileName fileName: String) -> String? {
        let ext = (fileName as NSString).pathExtension.lowercased()
        return supportedFileTypes.contains(ext) ? ext : nil
    }

    struct URLParseResult: Equatable {
        /// Unique, valid http(s) URLs in the order they were entered.
        var valid: [String] = []
        /// Non-blank lines that aren't http(s) URLs.
        var invalid: [String] = []
    }

    /// Split a multi-line field into URLs: trims each line, skips blanks and
    /// duplicates, and accepts only http and https URLs with a host.
    static func parseURLList(_ text: String) -> URLParseResult {
        var result = URLParseResult()
        var seen = Set<String>()
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            if isWebURL(trimmed) {
                result.valid.append(trimmed)
            } else {
                result.invalid.append(trimmed)
            }
        }
        return result
    }

    static func isWebURL(_ string: String) -> Bool {
        guard !string.contains(where: \.isWhitespace),
              let components = URLComponents(string: string),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty
        else { return false }
        return true
    }

    /// Match a card tag to a library tag by name, ignoring case and surrounding spaces.
    static func matchingTag(named name: String, in tags: [STTag]) -> STTag? {
        let key = name.trimmingCharacters(in: .whitespaces).lowercased()
        guard !key.isEmpty else { return nil }
        return tags.first { $0.name.trimmingCharacters(in: .whitespaces).lowercased() == key }
    }
}
