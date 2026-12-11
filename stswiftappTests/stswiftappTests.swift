import SwiftUI
//
//  stswiftappTests.swift
//  stswiftappTests
//

import Foundation
import Testing
@testable import stswiftapp

private func decodeLines(_ jsonl: String) throws -> [JSONValue] {
    try JSONDecoder().decode([JSONValue].self, from: Data(jsonl.utf8))
}

private func encodeObject(_ message: STChatMessage) throws -> [String: Any] {
    let data = try JSONEncoder().encode(message)
    return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
}

@MainActor
struct ChatRoundTripTests {

    static let stMessage = """
    {"name":"Seraphina","is_user":false,"is_system":false,"send_date":"December 10, 2026 3:45pm",
     "mes":"Hello","extra":{"api":"openai","model":"gpt","token_count":42,"reasoning":"","bias":null},
     "swipe_id":0,"swipes":["Hello"],
     "swipe_info":[{"send_date":"December 10, 2026 3:45pm","gen_started":"2026-12-10T15:45:00.000Z","extra":{"token_count":42}}],
     "gen_started":"2026-12-10T15:45:00.000Z","force_avatar":"x.png","title":"t"}
    """

    @Test func unknownFieldsAndNonStringExtraSurviveRoundTrip() throws {
        let message = try JSONDecoder().decode(STChatMessage.self, from: Data(Self.stMessage.utf8))
        #expect(message.extra["token_count"] == .int(42))

        let out = try encodeObject(message)
        let original = try #require(try JSONSerialization.jsonObject(with: Data(Self.stMessage.utf8)) as? [String: Any])
        #expect(NSDictionary(dictionary: out).isEqual(to: original))
    }

    @Test func editUpdatesCurrentSwipeAndKeepsOtherFields() throws {
        var message = try JSONDecoder().decode(STChatMessage.self, from: Data(Self.stMessage.utf8))
        message.setText("Edited")
        let out = try encodeObject(message)
        #expect(out["mes"] as? String == "Edited")
        #expect(out["swipes"] as? [String] == ["Edited"])
        #expect(out["force_avatar"] as? String == "x.png")
        #expect((out["extra"] as? [String: Any])?["token_count"] as? Int == 42)
    }

    @Test func appendSwipeKeepsSwipeInfoParallel() throws {
        var message = try JSONDecoder().decode(STChatMessage.self, from: Data(Self.stMessage.utf8))
        message.appendSwipe("Second", sendDate: "later")
        let out = try encodeObject(message)
        #expect(out["swipes"] as? [String] == ["Hello", "Second"])
        #expect(out["swipe_id"] as? Int == 1)
        let info = try #require(out["swipe_info"] as? [[String: Any]])
        #expect(info.count == 2)
        #expect(info[0]["gen_started"] as? String == "2026-12-10T15:45:00.000Z")
        #expect(info[1]["send_date"] as? String == "later")

        message.selectSwipe(0)
        #expect(message.mes == "Hello")
        #expect(message.sendDate == "December 10, 2026 3:45pm")
        #expect(message.extra["token_count"] == .int(42))
    }

    @Test func appendSwipePadsMissingSwipeInfo() {
        var message = STChatMessage(raw: ["name": .string("A"), "mes": .string("one"), "is_user": .bool(false)])
        message.appendSwipe("two", sendDate: "d2")
        let info = message.jsonObject["swipe_info"]?.arrayValue
        #expect(message.swipes == ["one", "two"])
        #expect(info?.count == 2)
    }

    @Test func headerIsSplitOffAndWrittenBack() throws {
        let lines = try decodeLines("""
        [{"user_name":"Me","character_name":"Bot","create_date":"2026-01-01@10h00m00s","chat_metadata":{"integrity":"abc","note_prompt":"x"}},
         {"name":"Bot","is_user":false,"mes":"hi"}]
        """)
        let file = STChatFile.split(lines)
        #expect(file.header?["chat_metadata"]?.objectValue?["integrity"] == .string("abc"))
        #expect(file.messages.map(\.mes) == ["hi"])
        #expect(STChatFile.lines(header: file.header, messages: file.messages) == lines)
    }

    @Test func groupChatWithoutHeaderKeepsFirstMessage() throws {
        let lines = try decodeLines("""
        [{"name":"A","is_user":false,"mes":"first"},{"name":"B","is_user":false,"mes":"second"}]
        """)
        let file = STChatFile.split(lines)
        #expect(file.header == nil)
        #expect(file.messages.map(\.mes) == ["first", "second"])
    }

    @Test func legacyPlaceholderHeaderIsDropped() throws {
        let lines = try decodeLines("""
        [{"name":"h","is_user":false,"is_system":true,"send_date":"","mes":"","extra":{}},
         {"name":"Bot","is_user":false,"mes":"hi"}]
        """)
        let file = STChatFile.split(lines)
        #expect(file.header == nil)
        #expect(file.messages.map(\.mes) == ["hi"])
    }
}

@MainActor
struct SettingsMergeTests {

    @Test func onlyChangedValuesAreWritten() {
        let baseline: [String: Any] = ["oai_settings.temp_openai": 0.7, "oai_settings.openai_model": "a", "repetition_penalty": 1.0]
        let current: [String: Any] = ["oai_settings.temp_openai": 0.9, "oai_settings.openai_model": "a", "repetition_penalty": 1.0]
        let changes = SettingsStore.changedValues(current, from: baseline)
        #expect(Array(changes.keys) == ["oai_settings.temp_openai"])
    }

    @Test func applyKeepsUnrelatedSettingsAndRemovesNulls() {
        var server: [String: Any] = [
            "power_user": ["personas": ["a.png": "Alice"]],
            "oai_settings": ["temp_openai": 1.0, "openai_model": "web-changed", "seed": 5, "assistant_prefill": "keep"],
        ]
        SettingsStore.apply(["oai_settings.temp_openai": 0.5, "oai_settings.seed": NSNull()], to: &server)
        let oai = server["oai_settings"] as? [String: Any]
        #expect(oai?["temp_openai"] as? Double == 0.5)
        #expect(oai?["openai_model"] as? String == "web-changed")
        #expect(oai?["assistant_prefill"] as? String == "keep")
        #expect(oai?["seed"] == nil)
        #expect((server["power_user"] as? [String: Any])?["personas"] != nil)
    }

    @Test func personaWriteKeepsOtherPersonasAndExtraFields() {
        var settings: [String: Any] = ["power_user": [
            "personas": ["a.png": "Alice", "b.png": "Bob"],
            "persona_descriptions": ["a.png": ["description": "old", "connections": [["type": "character", "id": "x"]], "future_field": 1]],
            "default_persona": "a.png",
        ]]
        let alice = STPersona(avatarId: "a.png", name: "Alice 2", description: "new", title: "", position: 0, depth: 2, role: 0, lorebook: "", isDefault: false)
        PersonaListViewModel.write(alice, into: &settings)

        let powerUser = settings["power_user"] as? [String: Any]
        let names = powerUser?["personas"] as? [String: Any]
        let entry = (powerUser?["persona_descriptions"] as? [String: Any])?["a.png"] as? [String: Any]
        #expect(names?["b.png"] as? String == "Bob")
        #expect(names?["a.png"] as? String == "Alice 2")
        #expect(entry?["description"] as? String == "new")
        #expect(entry?["future_field"] as? Int == 1)
        #expect((entry?["connections"] as? [Any])?.count == 1)

        PersonaListViewModel.remove(avatarId: "a.png", from: &settings)
        let after = settings["power_user"] as? [String: Any]
        #expect((after?["personas"] as? [String: Any])?["a.png"] == nil)
        #expect(after?["default_persona"] is NSNull)
    }
}

@MainActor
struct ActivePresetTests {

    @Test func activePresetIsWrittenToOAISettings() {
        var server: [String: Any] = ["oai_settings": ["preset_settings_openai": "Default", "temp_openai": 1.0]]
        SettingsStore.apply(["oai_settings.preset_settings_openai": "Creative"], to: &server)
        let oai = server["oai_settings"] as? [String: Any]
        #expect(oai?["preset_settings_openai"] as? String == "Creative")
        #expect(oai?["temp_openai"] as? Double == 1.0)
    }
}

@MainActor
struct ProviderModelTests {

    @Test func modelKeyPerProvider() {
        #expect(SettingsStore.modelKey(for: "openai") == "openai_model")
        #expect(SettingsStore.modelKey(for: "custom") == "custom_model")
        #expect(SettingsStore.modelKey(for: "claude") == "claude_model")
        #expect(SettingsStore.modelKey(for: "makersuite") == "google_model")
    }

    @Test func hydrateReadsTheCurrentProvidersModel() {
        let store = SettingsStore()
        store.hydrate(from: ["oai_settings": [
            "chat_completion_source": "custom",
            "openai_model": "gpt-4-turbo",
            "custom_model": "mimo-v2",
            "repetition_penalty_openai": 1.1,
        ]])
        #expect(store.model == "mimo-v2")
        #expect(store.repetitionPenalty == 1.1)
    }

    @Test func presetUsesPresetFieldNames() {
        let store = SettingsStore()
        store.hydrate(from: ["oai_settings": ["chat_completion_source": "custom", "custom_model": "old"]])
        store.applyPresetFields([
            "custom_model": "new-model", "openai_model": "ignored",
            "temperature": 0.0, "openai_max_tokens": 4096, "frequency_penalty": 0.3,
            "stream_openai": false, "seed": -1,
        ])
        #expect(store.model == "new-model")
        #expect(store.temperature == 0.0)
        #expect(store.maxTokens == 4096)
        #expect(store.frequencyPenalty == 0.3)
        #expect(store.streamEnabled == false)
        #expect(store.seed == 0)
    }

    @Test func presetConnectionIsSkippedWhenUnbound() {
        let store = SettingsStore()
        store.hydrate(from: ["oai_settings": ["chat_completion_source": "custom", "custom_model": "keep"]])
        store.applyPresetFields(["chat_completion_source": "claude", "claude_model": "x", "temperature": 0.5], includeConnection: false)
        #expect(store.chatCompletionSource == "custom")
        #expect(store.model == "keep")
        #expect(store.temperature == 0.5)
    }
}

struct ProviderNameTests {
    @Test func knownAndUnknownProviderNames() {
        #expect(ChatCompletionProvider.name(for: "makersuite") == "Google AI Studio")
        #expect(ChatCompletionProvider.name(for: "azure_openai") == "Azure OpenAI")
        #expect(ChatCompletionProvider.name(for: "something_new") == "something_new")
        #expect(Set(ChatCompletionProvider.all.map(\.id)).count == ChatCompletionProvider.all.count)
    }
}

struct DetailsParserTests {
    @Test func plainTextIsOneSegment() {
        #expect(DetailsParser.segments("hello *there*") == [.text("hello *there*")])
    }

    @Test func detailsWithoutSummary() {
        #expect(DetailsParser.segments("<details>hi</details>") ==
                [.details(summary: nil, body: [.text("hi")], isOpen: false)])
    }

    @Test func summaryOpenAttributeAndSurroundingText() {
        let text = "Before\n<DETAILS open>\n<summary>**Stats**</summary>\nHP: 10\n</details>\nAfter"
        #expect(DetailsParser.segments(text) == [
            .text("Before"),
            .details(summary: "**Stats**", body: [.text("HP: 10")], isOpen: true),
            .text("After"),
        ])
    }

    @Test func nestedAndUnclosedBlocks() {
        let text = "<details><summary>A</summary>x<details><summary>B</summary>y</details>z"
        #expect(DetailsParser.segments(text) == [
            .details(summary: "A", body: [
                .text("x"),
                .details(summary: "B", body: [.text("y")], isOpen: false),
                .text("z"),
            ], isOpen: false),
        ])
    }

    @Test func tagsInCodeStayText() {
        let text = "Use `<details>` like this"
        #expect(DetailsParser.segments(text) == [.text(text)])
        let fenced = "```\n<details>hi</details>\n```"
        #expect(DetailsParser.segments(fenced) == [.text(fenced)])
    }
}

struct QuoteContrastTests {
    let systemBlue = RGBColor(red: 0, green: 122 / 255, blue: 1)

    @Test func blueQuoteOnBlueBubbleIsLightened() {
        let fixed = systemBlue.readable(on: systemBlue, toward: .white)
        #expect(fixed.contrast(with: systemBlue) >= 3)
        #expect(fixed.luminance > systemBlue.luminance) // lightened toward the white text
        #expect(fixed != .white && fixed.blue >= fixed.red) // still bluish, not plain white
    }

    @Test func readableColourIsUnchanged() {
        let yellow = RGBColor(red: 1, green: 0.9, blue: 0.3)
        #expect(yellow.readable(on: systemBlue) == yellow)
    }

    @Test func darkColourOnLightBackgroundIsDarkened() {
        let paleGrey = RGBColor(red: 0.9, green: 0.9, blue: 0.92)
        let fixed = RGBColor(red: 0.95, green: 0.95, blue: 1).readable(on: paleGrey)
        #expect(fixed.contrast(with: paleGrey) >= 3)
        #expect(fixed.luminance < paleGrey.luminance)
    }

    @Test func contrastMatchesWCAG() {
        #expect(abs(RGBColor.white.contrast(with: .black) - 21) < 0.01)
    }
}

@MainActor struct ChatListMatchingTests {
    func character(_ name: String, avatar: String) throws -> STCharacter {
        try JSONDecoder().decode(STCharacter.self, from: Data(#"{"name":"\#(name)","avatar":"\#(avatar)"}"#.utf8))
    }
    func chat(_ file: String, avatar: String?, last: Double, mes: String) throws -> STChat {
        var json: [String: Any] = ["file_name": file, "last_mes": last, "mes": mes]
        if let avatar { json["avatar"] = avatar }
        return try JSONDecoder().decode(STChat.self, from: JSONSerialization.data(withJSONObject: json))
    }

    @Test func sameNamedCharactersKeepTheirOwnChats() throws {
        let dane = try character("Dane", avatar: "Dane.png")
        let dane1 = try character("Dane", avatar: "Dane1.png")
        let chats = [
            try chat("Dane - a.jsonl", avatar: "Dane.png", last: 300, mes: "newest"),
            try chat("Dane - b.jsonl", avatar: "Dane1.png", last: 200, mes: "other card"),
            try chat("Dane - c.jsonl", avatar: "Dane.png", last: 100, mes: "older"),
        ]
        #expect(HomeViewModel.recentChat(for: dane, in: chats)?.mes == "newest")
        #expect(HomeViewModel.recentChat(for: dane1, in: chats)?.mes == "other card")
        #expect(HomeViewModel.sorted([dane1, dane], by: chats).map(\.avatar) == ["Dane.png", "Dane1.png"])
    }

    @Test func chatsWithoutAvatarFallBackToTheName() throws {
        let vi = try character("vi", avatar: "vi.png")
        let chats = [try chat("vi - 2026.jsonl", avatar: nil, last: 1, mes: "hi")]
        #expect(HomeViewModel.recentChat(for: vi, in: chats)?.mes == "hi")
        #expect(HomeViewModel.recentChat(for: try character("v", avatar: "v.png"), in: chats) == nil)
    }
}

struct ChatListFormatTests {
    let calendar = Calendar(identifier: .gregorian)
    var now: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 15))! }
    func daysAgo(_ days: Int, hour: Int = 10) -> Date {
        let day = calendar.date(byAdding: .day, value: -days, to: now)!
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day)!
    }

    @Test func timestampsFollowIMessage() {
        #expect(ChatListFormat.timestamp(daysAgo(0), now: now, calendar: calendar)
                == daysAgo(0).formatted(date: .omitted, time: .shortened))
        #expect(ChatListFormat.timestamp(daysAgo(1), now: now, calendar: calendar) == "Yesterday")
        #expect(ChatListFormat.timestamp(daysAgo(3), now: now, calendar: calendar)
                == daysAgo(3).formatted(.dateTime.weekday(.wide)))
        #expect(ChatListFormat.timestamp(daysAgo(10), now: now, calendar: calendar)
                == daysAgo(10).formatted(.dateTime.month(.defaultDigits).day().year(.twoDigits)))
    }

    @Test func previewIsPlainText() {
        #expect(ChatListFormat.preview("*the phone hit her vision*\n\n\"**Hi**\" she said") ==
                "the phone hit her vision \"Hi\" she said")
        #expect(ChatListFormat.preview("<details><summary>Stats</summary>HP 10</details> ok") == "Stats HP 10 ok")
        #expect(ChatListFormat.preview("# Title\n> quote\nsnake_case __under__") == "Title quote snake_case under")
    }
}

@MainActor struct MarkdownRendererTests {
    @Test func quotesAreColouredAndLineBreaksKept() {
        let rendered = MarkdownRenderer.render("He said \"hi *there*\" and left.\nNext line", quoteColor: .red)
        #expect(String(rendered.characters) == "He said \"hi there\" and left.\nNext line")
        let coloured = rendered.runs.filter { $0.uiKit.foregroundColor == UIColor(Color.red) }
            .map { String(rendered[$0.range].characters) }.joined()
        #expect(coloured == "hi there")
    }
}
