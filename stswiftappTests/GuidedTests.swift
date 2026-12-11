import Testing
import Foundation
@testable import stswiftapp

@MainActor struct GuidedTests {
    let history = (1...5).map { STPromptMessage(role: $0 % 2 == 0 ? "assistant" : "user", content: "m\($0)") }

    @Test func injectionsLandAtTheirDepth() {
        let messages = GuidedPrompting.assemble(
            system: "sys",
            history: history,
            injects: [(id: "b", inject: ScriptInject(value: "guide-b", depth: 4)),
                      (id: "a", inject: ScriptInject(value: "guide-a", depth: 4)),
                      (id: "top", inject: ScriptInject(value: "after-sys", position: 0))],
            ephemeral: [ScriptInject(value: "now", depth: 0, role: .user)]
        )
        #expect(messages.map(\.content) == ["sys\nafter-sys", "m1", "guide-a", "guide-b", "m2", "m3", "m4", "m5", "now"])
        #expect(messages.last?.role == "user")
        #expect(messages[2].role == "system")
    }

    @Test func depthBeyondHistoryGoesFirstAndEmptyGuidesAreSkipped() {
        let messages = GuidedPrompting.assemble(
            system: "sys", history: Array(history.prefix(2)),
            injects: [(id: "deep", inject: ScriptInject(value: "deep", depth: 10)),
                      (id: "blank", inject: ScriptInject(value: "  "))])
        #expect(messages.map(\.content) == ["sys", "deep", "m1", "m2"])
    }

    @Test func scriptInjectsRoundTripThroughTheChatHeader() {
        var header: [String: JSONValue] = [
            "chat_metadata": .object([
                "note_prompt": .string("keep me"),
                "script_injects": .object([
                    "situation": .object(["value": .string("[Current situation: x]"), "position": .int(1),
                                          "depth": .int(4), "scan": .bool(true), "role": .int(0),
                                          "filter": .null]),
                ]),
            ]),
        ]
        var injects = ScriptInject.all(in: header)
        #expect(injects["situation"]?.value == "[Current situation: x]")
        injects["Custom"] = ScriptInject(value: "custom", depth: 2, role: .assistant)
        ScriptInject.store(injects, in: &header)

        let metadata = header["chat_metadata"]?.objectValue
        #expect(metadata?["note_prompt"] == .string("keep me"))
        let situation = metadata?["script_injects"]?.objectValue?["situation"]?.objectValue
        #expect(situation?["filter"] == .null) // unknown fields kept
        #expect(ScriptInject.all(in: header)["Custom"]?.role == .assistant)

        ScriptInject.store([:], in: &header)
        #expect(header["chat_metadata"]?.objectValue?["script_injects"] == nil)
        #expect(header["chat_metadata"]?.objectValue?["note_prompt"] == .string("keep me"))
    }

    @Test func promptFillingAndJoining() {
        #expect(GuidedPrompt.fill("[Do this: {{input}}]", input: "  run ") == "[Do this: run]")
        #expect(GuidedPrompt.fill(GuidedPrompt.guidedContinue.defaultText, input: "").hasSuffix("any of it.]"))
        #expect(GuidedPrompt.fill("{{message}} / {{input}}", input: "b", message: "a") == "a / b")
        #expect(GuidedPrompting.join("He paused", "and smiled.") == "He paused and smiled.")
        #expect(GuidedPrompting.join("He paused", ", then smiled.") == "He paused, then smiled.")
        #expect(GuidedPrompting.join("He paused ", "then") == "He paused then")
    }

    @Test func responseTextAcrossProviderShapes() throws {
        func data(_ object: Any) throws -> Data { try JSONSerialization.data(withJSONObject: object) }
        #expect(GuidedPrompting.responseText(try data(["choices": [["message": ["content": "openai"]]]])) == "openai")
        #expect(GuidedPrompting.responseText(try data(["content": [["type": "text", "text": "claude"]]])) == "claude")
        #expect(GuidedPrompting.responseText(try data(["candidates": [["content": ["parts": [["text": "gemini"]]]]]])) == "gemini")
        #expect(GuidedPrompting.responseText(Data("not json".utf8)) == nil)
    }

    @Test func promptOverridesPersistAndReset() throws {
        let defaults = try #require(UserDefaults(suiteName: "guided-tests-\(UUID().uuidString)"))
        let settings = GuidedSettings(defaults: defaults)
        settings.setPrompt(.spellcheck, to: "custom {{input}}")
        settings.values.autoThinking = true
        let reloaded = GuidedSettings(defaults: defaults)
        #expect(reloaded.prompt(.spellcheck) == "custom {{input}}")
        #expect(reloaded.autoGuides == [.thinking])
        reloaded.resetPrompt(.spellcheck)
        #expect(reloaded.prompt(.spellcheck) == GuidedPrompt.spellcheck.defaultText)
        #expect(!reloaded.isCustomized(.spellcheck))
    }
}
