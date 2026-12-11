import SwiftUI

/// Persistent guides for one chat: notes added to the prompt for every reply until removed.
struct GuidesSheet: View {
    let viewModel: ChatViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var focus = ""
    @State private var editing: EditTarget?
    @State private var confirmDeleteAll = false

    private struct EditTarget: Identifiable {
        let id: String
        var text: String
    }

    private var guides: [(id: String, inject: ScriptInject)] {
        viewModel.scriptInjects.map { (id: $0.key, inject: $0.value) }.sorted { $0.id < $1.id }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if guides.isEmpty {
                        Text("No guides in this chat yet.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(guides, id: \.id) { guide in
                        Button {
                            editing = EditTarget(id: guide.id, text: guide.inject.value)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Label(GuideKind.title(forInjectID: guide.id),
                                      systemImage: GuideKind(injectID: guide.id)?.systemImage ?? "text.quote")
                                    .font(.subheadline.weight(.semibold))
                                Text(guide.inject.value)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(3)
                            }
                            .padding(.vertical, 2)
                        }
                        .tint(.primary)
                        .swipeActions {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                viewModel.deleteGuide(id: guide.id)
                            }
                        }
                    }
                } header: {
                    Text("Active Guides")
                } footer: {
                    Text("Guides are added to the prompt for every reply in this chat until you delete them. They're saved with the chat, so SillyTavern on the web uses them too. Tap one to edit it.")
                }

                Section {
                    TextField("Focus for the situation guide (optional)", text: $focus, axis: .vertical)
                        .lineLimit(1...3)
                    ForEach(GuideKind.allCases.filter { $0 != .custom }) { kind in
                        Button {
                            Task { await viewModel.generateGuide(kind, focus: kind == .situational ? focus : "") }
                        } label: {
                            HStack {
                                Label(kind.title, systemImage: kind.systemImage)
                                Spacer()
                                if viewModel.guidedStatus?.contains(kind.title) == true {
                                    ProgressView()
                                } else if viewModel.scriptInjects[kind.rawValue] != nil {
                                    Text("Rewrite").font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .disabled(viewModel.isBusy)
                    }
                    Button {
                        editing = EditTarget(id: GuideKind.custom.rawValue,
                                             text: viewModel.scriptInjects[GuideKind.custom.rawValue]?.value ?? "")
                    } label: {
                        Label("Write a Custom Guide", systemImage: GuideKind.custom.systemImage)
                    }
                } header: {
                    Text("Write a Guide")
                } footer: {
                    Text("The model reads the chat and writes the guide. Each one is a separate request to your API.")
                }

                if !guides.isEmpty {
                    Section {
                        Button("Delete All Guides", role: .destructive) { confirmDeleteAll = true }
                    }
                }
            }
            .navigationTitle("Guides")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .confirmationDialog("Delete all guides in this chat?", isPresented: $confirmDeleteAll, titleVisibility: .visible) {
                Button("Delete All Guides", role: .destructive) { viewModel.deleteAllGuides() }
            }
            .sheet(item: $editing) { target in
                GuideEditorView(title: GuideKind.title(forInjectID: target.id), text: target.text) { text in
                    viewModel.setGuide(id: target.id, text: text)
                }
            }
        }
    }
}

/// Edits one guide's text. Saving empty text deletes the guide.
struct GuideEditorView: View {
    let title: String
    @State var text: String
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            TextEditor(text: $text)
                .padding(.horizontal)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { onSave(text); dismiss() }
                    }
                }
        }
    }
}
