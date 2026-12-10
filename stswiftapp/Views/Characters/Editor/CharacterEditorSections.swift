import SwiftUI

// MARK: - Main text fields

struct EditorBasicsSections: View {
    @Bindable var model: CharacterEditorModel

    var body: some View {
        Section {
            TextField("Name", text: $model.draft.name)
                .textInputAutocapitalization(.words)
        } header: {
            Text("Name")
        } footer: {
            if model.isEditing {
                Text("Required. Changing the name renames the character's file and its chats.")
            } else {
                Text("Required.")
            }
        }

        Section {
            EditorLongTextField(title: "Description", text: $model.draft.description,
                                placeholder: "Who the character is, how they look and act")
        } footer: {
            Text("You can use {{char}} and {{user}} in any field; they're replaced in chats.")
        }

        Section {
            EditorLongTextField(title: "First message", text: $model.draft.firstMes,
                                placeholder: "The character's opening message")
        }

        EditorGreetingsSection(model: model)

        Section {
            EditorLongTextField(title: "Personality summary", text: $model.draft.personality,
                                placeholder: "A short summary of the character's personality")
        }

        Section {
            EditorLongTextField(title: "Scenario", text: $model.draft.scenario,
                                placeholder: "The circumstances of the conversation")
        }

        Section {
            EditorLongTextField(title: "Example dialogue", text: $model.draft.mesExample,
                                placeholder: "<START>\n{{user}}: Hello!\n{{char}}: Hi there.")
        } footer: {
            Text("Start each example block with <START> on its own line.")
        }

        Section {
            EditorLongTextField(title: "Creator's notes", text: $model.draft.creatorNotes,
                                placeholder: "Notes for people who use this card", showsTokens: false)
        } footer: {
            Text("Not sent to the model.")
        }

        EditorTokenTotalSection(model: model)
    }
}

/// Total for the fields sent with every prompt.
struct EditorTokenTotalSection: View {
    var model: CharacterEditorModel

    var body: some View {
        Section {
            LabeledContent("Permanent tokens",
                           value: CharacterTokenEstimate.label(CharacterTokenEstimate.permanentTokens(model.draft)))
        } footer: {
            Text("Description, personality, scenario, first message, example dialogue, main prompt and post-history instructions. An estimate only.")
        }
    }
}

// MARK: - Alternate greetings

struct EditorGreetingsSection: View {
    @Bindable var model: CharacterEditorModel

    var body: some View {
        Section {
            ForEach($model.greetings) { $greeting in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Greeting \((model.greetings.firstIndex { $0.id == greeting.id } ?? 0) + 2)")
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Menu {
                            Button("Move up", systemImage: "arrow.up") { model.moveGreeting(greeting.id, by: -1) }
                            Button("Move down", systemImage: "arrow.down") { model.moveGreeting(greeting.id, by: 1) }
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                withAnimation { model.deleteGreeting(greeting.id) }
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .buttonStyle(.borderless)
                    }
                    EditorLongTextField(title: "Message", text: $greeting.text, placeholder: "Alternate opening message")
                }
            }
            Button {
                withAnimation { model.addGreeting() }
            } label: {
                Label("Add greeting", systemImage: "plus")
            }
        } header: {
            Text("Alternate greetings")
        } footer: {
            Text("Other ways to start a chat. Empty greetings are dropped when you save.")
        }
    }
}

// MARK: - Tags

struct EditorTagsSection: View {
    @Bindable var model: CharacterEditorModel
    @State private var newTag = ""
    private let store = CharacterLibraryStore.shared

    var body: some View {
        Section {
            if !model.draft.tags.isEmpty {
                EditorFlowLayout {
                    ForEach(model.draft.tags, id: \.self) { tag in
                        HStack(spacing: 4) {
                            Text(tag)
                            Button {
                                model.draft.tags.removeAll { $0 == tag }
                            } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove tag \(tag)")
                        }
                        .font(.caption)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Capsule().fill(Color(.secondarySystemFill)))
                    }
                }
            }
            HStack {
                TextField("Add a tag", text: $newTag)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit(commitTag)
                Button("Add", action: commitTag)
                    .buttonStyle(.borderless)
                    .disabled(newTag.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        } header: {
            Text("Tags")
        } footer: {
            Text("Saved inside the card. Separate several with commas.")
        }

        Section {
            NavigationLink {
                TagPickerView(selection: $model.libraryTags)
            } label: {
                LabeledContent("Library tags") {
                    if model.libraryTags.isEmpty {
                        Text("None").foregroundStyle(.secondary)
                    }
                }
            }
            if !model.libraryTags.isEmpty {
                EditorFlowLayout {
                    ForEach(model.libraryTags, id: \.self) { id in
                        if let tag = store.tags.first(where: { $0.id == id }) { TagChip(tag: tag) }
                    }
                }
            }
        } footer: {
            Text("Used to filter your library. Kept in your SillyTavern settings, not in the card.")
        }
    }

    private func commitTag() {
        model.addCardTags(from: newTag)
        newTag = ""
    }
}

// MARK: - Character's Note

struct EditorCharacterNoteSection: View {
    @Bindable var model: CharacterEditorModel

    var body: some View {
        Section {
            EditorLongTextField(title: "Note", text: $model.draft.depthPrompt,
                                placeholder: "Text inserted into the chat history")
            Stepper(value: $model.draft.depthPromptDepth, in: 0...999) {
                LabeledContent("Depth", value: "\(model.draft.depthPromptDepth)")
            }
            Picker("Role", selection: $model.draft.depthPromptRole) {
                Text("System").tag("system")
                Text("User").tag("user")
                Text("Assistant").tag("assistant")
            }
        } header: {
            Text("Character's Note")
        } footer: {
            Text("Inserted this many messages from the end of the chat (0 is the very end).")
        }
    }
}

// MARK: - Lorebook

struct EditorLorebookSection: View {
    @Bindable var model: CharacterEditorModel
    @State private var worldInfo = WorldInfoViewModel()

    var body: some View {
        Section {
            Picker("Lorebook", selection: $model.draft.world) {
                Text("None").tag("")
                ForEach(options, id: \.self) { name in Text(name).tag(name) }
            }
            if let error = worldInfo.errorMessage {
                Text(error).font(.caption).foregroundStyle(.red)
            }
        } header: {
            Text("Lorebook")
        } footer: {
            Text("A World Info file used whenever this character is in a chat.")
        }
        .task { await worldInfo.loadFiles() }
    }

    /// Available files, plus the current value if it isn't listed (so it isn't lost).
    private var options: [String] {
        var names = worldInfo.files.map(\.fileID)
        let current = model.draft.world
        if !current.isEmpty, !names.contains(current) { names.insert(current, at: 0) }
        return names
    }
}

// MARK: - Advanced

struct EditorAdvancedSection: View {
    @Bindable var model: CharacterEditorModel
    @State private var expanded = false

    var body: some View {
        Section {
            DisclosureGroup("Advanced", isExpanded: $expanded) {
                EditorLongTextField(title: "Main prompt override", text: $model.draft.systemPrompt,
                                    placeholder: "Replaces the main prompt. {{original}} keeps the default.")
                EditorLongTextField(title: "Post-history instructions", text: $model.draft.postHistoryInstructions,
                                    placeholder: "Sent after the chat history")
                TextField("Creator", text: $model.draft.creator)
                TextField("Character version", text: $model.draft.characterVersion)
                VStack(alignment: .leading) {
                    LabeledContent("Talkativeness", value: String(format: "%.2f", model.draft.talkativeness))
                    Slider(value: $model.draft.talkativeness, in: 0...1, step: 0.05)
                    Text("How often the character speaks in group chats.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Toggle("Favorite", isOn: $model.draft.fav)
            }
        }
    }
}
