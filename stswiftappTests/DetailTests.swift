import Testing
import Foundation
@testable import stswiftapp

@MainActor
struct DetailTests {
    private func character(avatar: String = "A.png", created: String? = "2024-01-01", added: Double? = nil) -> STCharacter {
        STCharacter(
            name: "A", description: "", personality: "", scenario: "", firstMes: "", mesExample: "",
            creatorNotes: "", systemPrompt: "", postHistoryInstructions: "", alternateGreetings: [], tags: [],
            creator: "", characterVersion: "", talkativeness: 0.5, fav: false, createDate: created,
            avatar: avatar, dateAdded: added, dateLastChat: nil, chatSize: nil, dataSize: nil,
            spec: nil, specVersion: nil
        )
    }

    @Test func tokenEstimateRoundsUp() {
        #expect(CharacterProfileInfo.tokenEstimate(characterCount: 0) == 0)
        #expect(CharacterProfileInfo.tokenEstimate(characterCount: 1) == 1)
        #expect(CharacterProfileInfo.tokenEstimate(characterCount: 335) == 100)
        #expect(CharacterProfileInfo.tokenEstimate(characterCount: 336) == 101)
    }

    @Test func permanentTokensCountsOnlyPermanentFields() {
        var d = STCharacterDraft()
        d.description = String(repeating: "a", count: 100)
        d.personality = "bb"; d.scenario = "cc"; d.firstMes = "dd"; d.mesExample = "ee"
        d.systemPrompt = "ff"; d.postHistoryInstructions = "gg"
        d.creatorNotes = String(repeating: "x", count: 1000)
        d.depthPrompt = String(repeating: "y", count: 1000)
        #expect(CharacterProfileInfo.permanentCharacterCount(d) == 112)
        #expect(CharacterProfileInfo.permanentTokens(d) == 34)
    }

    @Test func sizeAndDateText() {
        #expect(CharacterProfileInfo.sizeText(nil) == nil)
        #expect(CharacterProfileInfo.sizeText(0) != nil)
        #expect(CharacterProfileInfo.date(fromMilliseconds: nil) == nil)
        #expect(CharacterProfileInfo.date(fromMilliseconds: 0) == nil)
        #expect(CharacterProfileInfo.date(fromMilliseconds: 1000)?.timeIntervalSince1970 == 1)
    }

    @Test func statRowsShowNeverWithoutLastChat() {
        let rows = CharacterProfileInfo.statRows(character: character(), draft: STCharacterDraft())
        #expect(rows.first { $0.label == "Last chat" }?.value == "Never")
        #expect(rows.contains { $0.label == "Date added" } == false)
        #expect(rows.last?.label == "Permanent tokens")
    }

    @Test func greetingOptionsAreLabeled() {
        var d = STCharacterDraft()
        d.firstMes = "Hi"
        d.alternateGreetings = ["Hello", "Hey"]
        let options = CharacterProfileInfo.greetingOptions(d)
        #expect(options.map(\.label) == ["First message", "Greeting 2", "Greeting 3"])
        #expect(options.map(\.index) == [0, 1, 2])
        #expect(CharacterProfileInfo.hasAlternateGreetings(d))
        d.alternateGreetings = ["  "]
        #expect(!CharacterProfileInfo.hasAlternateGreetings(d))
    }

    @Test func chatIsBuiltFromConversation() throws {
        let json = #"{"file_name":"A - 1","file_size":"1 KB","message_count":3,"last_mes":5,"preview_message":"hi"}"#
        let info = try JSONDecoder().decode(STConversationInfo.self, from: Data(json.utf8))
        let chat = CharacterProfileInfo.chat(for: info, avatar: "A.png")
        #expect(chat.fileName == "A - 1.jsonl")
        #expect(chat.fileID == "A - 1")
        #expect(chat.chatItems == 3)
        #expect(chat.avatar == "A.png")
    }

    @Test func depthPromptAndBylineText() {
        #expect(CharacterProfileInfo.depthPromptText(depth: 4, role: "system") == "depth 4 · system")
        #expect(CharacterProfileHeader.byline(creator: "Bob", version: "1.2") == "by Bob · v1.2")
        #expect(CharacterProfileHeader.byline(creator: "", version: "v2") == "v2")
        #expect(CharacterProfileHeader.byline(creator: " ", version: "") == nil)
    }

    @Test func renamedAvatarFindsSameCard() {
        let old = character(avatar: "Old.png", created: "c1")
        let list = [character(avatar: "Other.png", created: "c2"), character(avatar: "New.png", created: "c1", added: 5)]
        #expect(CharacterProfileInfo.renamedAvatar(from: old, in: list) == "New.png")
        #expect(CharacterProfileInfo.renamedAvatar(from: old, in: [list[0]]) == nil)
        #expect(CharacterProfileInfo.renamedAvatar(from: character(created: nil), in: list) == nil)
    }
}
