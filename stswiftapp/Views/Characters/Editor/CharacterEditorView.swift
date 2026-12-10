import SwiftUI

enum CharacterEditorMode: Hashable {
    case create
    case edit(STCharacter)
}

/// Create or edit a character. Owned by the Editor work area.
struct CharacterEditorView: View {
    let mode: CharacterEditorMode
    /// Called after a successful save with the character's (possibly new) avatar file name.
    var onSaved: ((String) -> Void)? = nil

    @State private var model: CharacterEditorModel
    @State private var confirmDiscard = false
    @Environment(\.dismiss) private var dismiss

    init(mode: CharacterEditorMode, onSaved: ((String) -> Void)? = nil) {
        self.mode = mode
        self.onSaved = onSaved
        _model = State(initialValue: CharacterEditorModel(mode: mode))
    }

    var body: some View {
        content
            .navigationTitle(mode == .create ? "New Character" : "Edit Character")
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(true)
            .modifier(EditorDismissGuard(model: model))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    EditorSaveButton(model: model, action: save)
                }
            }
            .confirmationDialog("Discard changes?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Discard changes", role: .destructive) { dismiss() }
                Button("Keep editing", role: .cancel) {}
            } message: {
                Text("Your edits to this character won't be saved.")
            }
            .alert("Couldn't save", isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(model.errorMessage ?? "")
            }
            .task { await model.load() }
    }

    @ViewBuilder
    private var content: some View {
        switch model.loadState {
        case .loading:
            ProgressView("Loading character")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            ContentUnavailableView {
                Label("Couldn't load the character", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Retry") { Task { await model.load() } }
                    .buttonStyle(.borderedProminent)
            }
        case .loaded:
            CharacterEditorForm(model: model)
                .disabled(model.isSaving)
        }
    }

    private func cancel() {
        guard !model.isSaving else { return }
        if model.isDirty { confirmDiscard = true } else { dismiss() }
    }

    private func save() {
        Task {
            if let avatar = await model.save() {
                onSaved?(avatar)
                dismiss()
            }
        }
    }
}

/// Reads the dirty state in its own body so typing doesn't re-render the whole editor.
private struct EditorDismissGuard: ViewModifier {
    let model: CharacterEditorModel
    func body(content: Content) -> some View {
        content.interactiveDismissDisabled(model.isDirty || model.isSaving)
    }
}

private struct EditorSaveButton: View {
    let model: CharacterEditorModel
    let action: () -> Void

    var body: some View {
        if model.isSaving {
            ProgressView()
        } else {
            Button("Save", action: action)
                .disabled(!model.canSave)
        }
    }
}

struct CharacterEditorForm: View {
    @Bindable var model: CharacterEditorModel

    var body: some View {
        Form {
            EditorAvatarSection(model: model)
            EditorBasicsSections(model: model)
            EditorTagsSection(model: model)
            EditorCharacterNoteSection(model: model)
            EditorLorebookSection(model: model)
            EditorAdvancedSection(model: model)
        }
        .scrollDismissesKeyboard(.interactively)
    }
}
