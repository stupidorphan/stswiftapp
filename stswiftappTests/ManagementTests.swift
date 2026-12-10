import Testing
import Foundation
@testable import stswiftapp

@MainActor
struct ManagementTests {
    // MARK: Export file names

    @Test func exportFileNameAddsExtension() {
        #expect(CharacterManagementLogic.exportFileName(forCharacterNamed: "Alice", format: "png") == "Alice.png")
        #expect(CharacterManagementLogic.exportFileName(forCharacterNamed: "Alice Smith", format: "JSON") == "Alice Smith.json")
    }

    @Test func exportFileNameReplacesIllegalCharacters() {
        #expect(CharacterManagementLogic.exportFileName(forCharacterNamed: "A/B:C*D?", format: "png") == "A_B_C_D_.png")
        #expect(CharacterManagementLogic.exportFileName(forCharacterNamed: "a\nb", format: "png") == "a_b.png")
    }

    @Test func exportFileNameTrimsDotsAndSpaces() {
        #expect(CharacterManagementLogic.exportFileName(forCharacterNamed: "  ..Bob.. ", format: "json") == "Bob.json")
    }

    @Test func exportFileNameFallsBack() {
        #expect(CharacterManagementLogic.exportFileName(forCharacterNamed: "", format: "png") == "character.png")
        #expect(CharacterManagementLogic.exportFileName(forCharacterNamed: "...", format: "png") == "character.png")
        #expect(CharacterManagementLogic.exportFileName(forCharacterNamed: "///", format: "png") == "character.png")
    }

    @Test func exportFileNameKeepsUnicodeAndLimitsLength() {
        #expect(CharacterManagementLogic.exportFileName(forCharacterNamed: "アリス", format: "png") == "アリス.png")
        let long = String(repeating: "x", count: 300)
        #expect(CharacterManagementLogic.exportFileName(forCharacterNamed: long, format: "png").count == 104)
    }

    // MARK: File types

    @Test func importFileTypeDetection() {
        #expect(CharacterManagementLogic.importFileType(forFileName: "a.PNG") == "png")
        #expect(CharacterManagementLogic.importFileType(forFileName: "a.json") == "json")
        #expect(CharacterManagementLogic.importFileType(forFileName: "a.charx") == "charx")
        #expect(CharacterManagementLogic.importFileType(forFileName: "a.yml") == "yml")
        #expect(CharacterManagementLogic.importFileType(forFileName: "a.YAML") == "yaml")
        #expect(CharacterManagementLogic.importFileType(forFileName: "a.byaf") == "byaf")
        #expect(CharacterManagementLogic.importFileType(forFileName: "a.txt") == nil)
        #expect(CharacterManagementLogic.importFileType(forFileName: "noextension") == nil)
    }

    // MARK: URL list

    @Test func parseURLListTrimsAndSkipsBlanksAndDuplicates() {
        let text = "  https://chub.ai/characters/a/b  \n\n\nhttps://chub.ai/characters/a/b\nhttp://example.com/x\n"
        let result = CharacterManagementLogic.parseURLList(text)
        #expect(result.valid == ["https://chub.ai/characters/a/b", "http://example.com/x"])
        #expect(result.invalid.isEmpty)
    }

    @Test func parseURLListReportsInvalidLines() {
        let text = "ftp://example.com/a\nnot a url\nhttps://\njavascript:alert(1)\nhttps://ok.example/c"
        let result = CharacterManagementLogic.parseURLList(text)
        #expect(result.valid == ["https://ok.example/c"])
        #expect(result.invalid == ["ftp://example.com/a", "not a url", "https://", "javascript:alert(1)"])
    }

    @Test func parseURLListHandlesWindowsLineEndings() {
        let result = CharacterManagementLogic.parseURLList("https://a.example/1\r\nhttps://a.example/2")
        #expect(result.valid == ["https://a.example/1", "https://a.example/2"])
    }

    @Test func parseURLListEmpty() {
        #expect(CharacterManagementLogic.parseURLList("  \n ") == .init())
    }

    // MARK: Tag matching

    @Test func matchingTagIgnoresCase() {
        let tags = [STTag(id: "1", name: "Fantasy"), STTag(id: "2", name: "Sci-Fi")]
        #expect(CharacterManagementLogic.matchingTag(named: " fantasy ", in: tags)?.id == "1")
        #expect(CharacterManagementLogic.matchingTag(named: "SCI-FI", in: tags)?.id == "2")
        #expect(CharacterManagementLogic.matchingTag(named: "horror", in: tags) == nil)
        #expect(CharacterManagementLogic.matchingTag(named: "  ", in: tags) == nil)
    }
}
