import SwiftUI

// Guided Generations actions on the chat. Each one takes the message-box text as its
// instruction, remembers it for Restore Input, and clears the box.
extension ChatViewModel {
    private var settings: GuidedSettings { .shared }

    var lastMessageIsReply: Bool { messages.last.map { !$0.isUser } ?? false }
    var isBusy: Bool { isStreaming || guidedStatus != nil }

    // MARK: Persistent guides

    /// The chat's persistent guides, stored in its metadata the way SillyTavern's `/inject` does.
    var scriptInjects: [String: ScriptInject] {
        get { ScriptInject.all(in: chatHeader) }
        set {
            var header = chatHeader ?? STChatFile.newHeader(userName: userName, characterName: character.name)
            ScriptInject.store(newValue, in: &header)
            chatHeader = header
            save()
        }
    }

    func setGuide(id: String, text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var injects = scriptInjects
        if trimmed.isEmpty {
            injects.removeValue(forKey: id)
        } else {
            var inject = injects[id] ?? ScriptInject(value: trimmed, depth: settings.values.guideDepth)
            inject.value = trimmed
            injects[id] = inject
        }
        scriptInjects = injects
    }

    func deleteGuide(id: String) {
        var injects = scriptInjects
        injects.removeValue(forKey: id)
        scriptInjects = injects
    }

    func deleteAllGuides() { scriptInjects = [:] }

    /// Asks the model for a guide and stores it. `focus` narrows what it looks at.
    func generateGuide(_ kind: GuideKind, focus: String = "") async {
        guard let prompt = kind.prompt else { return }
        guard !messages.isEmpty else { errorMessage = "Start the chat before generating guides."; return }
        guidedStatus = "Writing \(kind.title) guide…"
        defer { guidedStatus = nil }
        var instruction = GuidedPrompt.fill(settings.prompt(prompt), input: focus.isEmpty ? "" : "Focus on: \(focus)")
        if let previous = scriptInjects[kind.rawValue]?.value, kind == .rules {
            instruction += "\n\nThe current list, to update (drop rules that no longer apply):\n\(previous)"
        }
        do {
            let text = try await quietGenerate(instruction: instruction, excluding: kind.rawValue)
            setGuide(id: kind.rawValue, text: kind.wrap(text))
        } catch {
            errorMessage = "Couldn't write the \(kind.title) guide: \(error.localizedDescription)"
        }
    }

    /// Regenerates the guides chosen in settings before a reply.
    func refreshAutoGuides() async {
        guard !messages.isEmpty else { return }
        for kind in settings.autoGuides { await generateGuide(kind) }
    }

    // MARK: Guided replies

    private func guidance(_ prompt: GuidedPrompt, _ input: String) -> ScriptInject? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || prompt == .guidedContinue else { return nil }
        return ScriptInject(value: GuidedPrompt.fill(settings.prompt(prompt), input: trimmed),
                            depth: 0, scan: false, role: settings.values.guidanceRole)
    }

    private func consume(_ input: Binding<String>) -> String {
        let text = input.wrappedValue
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { lastGuidedInput = text }
        input.wrappedValue = ""
        return text
    }

    /// A reply that follows the message-box text as direction, without sending it as a message.
    func guidedReply(_ input: Binding<String>) async {
        let text = consume(input)
        await generateResponse(characterName: character.name, userName: userName,
                               guidance: guidance(.guidedResponse, text))
    }

    /// A new swipe of the last reply, following the message-box text.
    func guidedSwipe(_ input: Binding<String>) async {
        guard lastMessageIsReply else { return }
        let text = consume(input)
        await generateResponse(characterName: character.name, userName: userName, mode: .swipe,
                               guidance: guidance(.guidedSwipe, text))
    }

    /// Continues the last reply, optionally following the message-box text.
    func guidedContinue(_ input: Binding<String>) async {
        guard lastMessageIsReply else { return }
        let text = consume(input)
        await generateResponse(characterName: character.name, userName: userName, mode: .continueLast,
                               guidance: guidance(.guidedContinue, text))
    }

    /// Expands the message-box outline into the user's next message from a chosen perspective.
    func guidedImpersonate(_ input: Binding<String>, perspective: GuidedPrompt) async {
        let outline = consume(input)
        let direction = MacroProcessor.substitute(
            GuidedPrompt.fill(settings.prompt(perspective), input: outline),
            characterName: character.name, userName: userName)
        await impersonate(into: input, direction: direction)
    }

    // MARK: Tools

    /// Rewrites the last reply as instructed and adds the result as a new swipe,
    /// so the original stays one swipe back.
    func correctLastReply(_ input: Binding<String>) async {
        guard let index = messages.indices.last, !messages[index].isUser else { return }
        let instructionText = input.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !instructionText.isEmpty else {
            errorMessage = "Type what to change in the message box first."
            return
        }
        guidedStatus = "Correcting the last reply…"
        defer { guidedStatus = nil }
        let original = messages[index].mes
        let instruction = GuidedPrompt.fill(settings.prompt(.corrections), input: instructionText, message: original)
        do {
            let text = try await quietGenerate(instruction: instruction, skipLastReply: true)
            guard messages.indices.contains(index), messages[index].mes == original else { return }
            lastGuidedInput = input.wrappedValue
            input.wrappedValue = ""
            messages[index].appendSwipe(text, sendDate: ISO8601DateFormatter().string(from: Date()))
            save()
        } catch {
            errorMessage = "Couldn't correct the reply: \(error.localizedDescription)"
        }
    }

    /// Fixes spelling and grammar in the message box.
    func fixSpelling(_ input: Binding<String>) async {
        let original = input.wrappedValue
        guard !original.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        guidedStatus = "Fixing spelling…"
        defer { guidedStatus = nil }
        let prompt = GuidedPrompt.fill(settings.prompt(.spellcheck), input: original)
        do {
            let text = try await quietGenerate(messages: [STPromptMessage(role: "user", content: prompt)])
            guard input.wrappedValue == original else { return } // the user kept typing
            lastGuidedInput = original
            input.wrappedValue = text
        } catch {
            errorMessage = "Couldn't fix spelling: \(error.localizedDescription)"
        }
    }

    /// Adds the message-box text to the chat as the user's message without asking for a reply.
    func sendWithoutReply(_ input: Binding<String>) {
        let text = input.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        input.wrappedValue = ""
        messages.append(STChatMessage(name: userName, isUser: true, isSystem: false,
                                      sendDate: ISO8601DateFormatter().string(from: Date()),
                                      mes: text, extra: [:], swipes: nil, swipeID: nil))
        save()
    }

    /// Puts back the text the last guided action took from the message box.
    func restoreInput(_ input: Binding<String>) {
        guard let lastGuidedInput else { return }
        input.wrappedValue = lastGuidedInput
    }

    // MARK: Background requests

    /// Sends the chat plus `instruction` and returns the reply, without adding it to the chat.
    /// `excluding` leaves out the guide being rewritten; `skipLastReply` drops the last reply.
    func quietGenerate(instruction: String, excluding guideID: String? = nil, skipLastReply: Bool = false) async throws -> String {
        let filled = MacroProcessor.substitute(instruction, characterName: character.name, userName: userName)
        var prompt: [STPromptMessage]
        if let guideID, let saved = chatHeader {
            // Build without the guide being replaced, then restore the header.
            var header = saved
            var injects = ScriptInject.all(in: header)
            injects.removeValue(forKey: guideID)
            ScriptInject.store(injects, in: &header)
            chatHeader = header
            prompt = buildPrompt(for: character.name, user: userName, skipLastAssistant: skipLastReply)
            chatHeader = saved
        } else {
            prompt = buildPrompt(for: character.name, user: userName, skipLastAssistant: skipLastReply)
        }
        prompt.append(STPromptMessage(role: "user", content: filled))
        return try await quietGenerate(messages: prompt)
    }

    /// A non-streaming request with the current API settings.
    func quietGenerate(messages prompt: [STPromptMessage]) async throws -> String {
        guard let config = loadAPIConfig() else { throw GuidedError.noAPI }
        let body = STGenerateRequest(
            type: "quiet",
            messages: prompt, model: config.model, temperature: config.temperature,
            maxTokens: config.maxTokens, maxCompletionTokens: config.maxCompletionTokens,
            stream: false, topP: config.topP, topK: config.topK,
            frequencyPenalty: config.frequencyPenalty, presencePenalty: config.presencePenalty,
            stop: config.stop, seed: config.seed,
            reverseProxy: config.reverseProxy, customURL: config.customURL,
            proxyPassword: config.proxyPassword,
            customIncludeBody: config.customIncludeBody, customIncludeHeaders: config.customIncludeHeaders,
            customExcludeBody: config.customExcludeBody,
            chatCompletionSource: config.chatCompletionSource,
            userName: userName, charName: character.name
        )
        let data = try await client.postRaw("/api/backends/chat-completions/generate", body: body)
        guard let text = GuidedPrompting.responseText(data)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { throw GuidedError.emptyResponse }
        return text
    }
}

enum GuidedError: LocalizedError {
    case noAPI, emptyResponse
    var errorDescription: String? {
        switch self {
        case .noAPI: "No API is set up. Go to Settings → API."
        case .emptyResponse: "The model returned an empty response."
        }
    }
}
