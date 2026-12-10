import SwiftUI

/// A titled block of text with a short preview and "Show more", optionally rendered
/// as SillyTavern markdown. Hidden when empty.
struct ProfileTextSection: View {
    let title: String
    let text: String
    var markdown = false
    var characterName = ""
    var userName = ""
    @State private var expanded: Bool

    init(title: String, text: String, markdown: Bool = false, characterName: String = "",
         userName: String = "", startExpanded: Bool = false) {
        self.title = title; self.text = text; self.markdown = markdown
        self.characterName = characterName; self.userName = userName
        _expanded = State(initialValue: startExpanded)
    }

    private let previewLines = 4

    var body: some View {
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Group {
                    if markdown {
                        MarkdownText(text: text, characterName: characterName, userName: userName)
                    } else {
                        Text(text).textSelection(.enabled)
                    }
                }
                .font(.body)
                .lineLimit(expanded ? nil : previewLines)
                if hasMore {
                    Button(expanded ? "Show less" : "Show more") {
                        withAnimation { expanded.toggle() }
                    }
                    .font(.caption)
                    .buttonStyle(.borderless)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var hasMore: Bool {
        text.components(separatedBy: "\n").count > previewLines || text.count > previewLines * 70
    }
}

/// The details rows of the profile, each hidden when its field is empty.
struct CharacterDetailSections: View {
    let draft: STCharacterDraft
    let characterName: String
    let userName: String
    @State private var greetingsExpanded = false

    var body: some View {
        Group {
            ProfileTextSection(title: "Creator's notes", text: draft.creatorNotes, markdown: true,
                               characterName: characterName, userName: userName, startExpanded: true)
            ProfileTextSection(title: "Description", text: draft.description)
            ProfileTextSection(title: "Personality", text: draft.personality)
            ProfileTextSection(title: "Scenario", text: draft.scenario)
            ProfileTextSection(title: "First message", text: draft.firstMes, markdown: true,
                               characterName: characterName, userName: userName)
            alternateGreetings
            ProfileTextSection(title: "Example dialogue", text: draft.mesExample)
            ProfileTextSection(title: "Main prompt override", text: draft.systemPrompt)
            ProfileTextSection(title: "Post-history instructions", text: draft.postHistoryInstructions)
            if !draft.depthPrompt.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ProfileTextSection(title: "Character's Note", text: draft.depthPrompt)
                    Text(CharacterProfileInfo.depthPromptText(depth: draft.depthPromptDepth, role: draft.depthPromptRole))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if !draft.world.isEmpty {
                LabeledContent("Linked lorebook", value: draft.world)
            }
        }
    }

    @ViewBuilder private var alternateGreetings: some View {
        let greetings = draft.alternateGreetings.filter { !$0.isEmpty }
        if !greetings.isEmpty {
            DisclosureGroup(isExpanded: $greetingsExpanded) {
                ForEach(Array(draft.alternateGreetings.enumerated()), id: \.offset) { index, text in
                    ProfileTextSection(title: "Greeting \(index + 2)", text: text, markdown: true,
                                       characterName: characterName, userName: userName)
                }
            } label: {
                HStack {
                    Text("Alternate greetings")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(greetings.count)").foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// The stats rows of the profile.
struct CharacterStatsSection: View {
    let rows: [CharacterProfileInfo.StatRow]

    var body: some View {
        ForEach(rows, id: \.label) { row in
            LabeledContent(row.label, value: row.value)
        }
    }
}
