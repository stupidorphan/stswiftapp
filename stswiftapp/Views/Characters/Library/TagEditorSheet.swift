import SwiftUI

/// Create a library tag, or edit a tag's name and colors.
struct TagEditorSheet: View {
    enum Mode {
        case create(name: String)
        case edit(STTag)
    }

    let mode: Mode
    /// Called with the saved tag after the sheet saved it.
    var onDone: ((STTag) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var store = CharacterLibraryStore.shared
    @State private var name: String
    @State private var useColors: Bool
    @State private var background: Color
    @State private var textColor: Color
    @State private var isSaving = false
    @State private var errorMessage: String?

    private static let defaultBackground = Color(.sRGB, red: 0.33, green: 0.47, blue: 0.85, opacity: 1)
    private static let defaultText = Color.white

    init(mode: Mode, onDone: ((STTag) -> Void)? = nil) {
        self.mode = mode
        self.onDone = onDone
        switch mode {
        case .create(let name):
            _name = State(initialValue: name)
            _useColors = State(initialValue: false)
            _background = State(initialValue: Self.defaultBackground)
            _textColor = State(initialValue: Self.defaultText)
        case .edit(let tag):
            let bg = Color(css: tag.color)
            let fg = Color(css: tag.color2)
            _name = State(initialValue: tag.name)
            _useColors = State(initialValue: bg != nil || fg != nil)
            _background = State(initialValue: bg ?? Self.defaultBackground)
            _textColor = State(initialValue: fg ?? Self.defaultText)
        }
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var previewTag: STTag {
        STTag(
            id: "preview", name: trimmedName.isEmpty ? "Tag" : trimmedName,
            color: useColors ? background.cssHex : "", color2: useColors ? textColor.cssHex : ""
        )
    }

    private var title: String {
        if case .create = mode { return "New tag" }
        return "Edit tag"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Tag name", text: $name)
                        .autocorrectionDisabled()
                }
                Section {
                    Toggle("Custom colors", isOn: $useColors.animation())
                    if useColors {
                        ColorPicker("Background", selection: $background)
                        ColorPicker("Text", selection: $textColor)
                    }
                }
                Section("Preview") {
                    TagChip(tag: previewTag)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }
                        .disabled(trimmedName.isEmpty || isSaving)
                }
            }
            .alert("Couldn't save tag", isPresented: Binding(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
            .interactiveDismissDisabled(isSaving)
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        let color = useColors ? background.cssHex : ""
        let color2 = useColors ? textColor.cssHex : ""
        do {
            let saved: STTag
            switch mode {
            case .create:
                saved = try await store.createTag(name: trimmedName, color: color, color2: color2)
            case .edit(var tag):
                tag.name = trimmedName
                tag.color = color
                tag.color2 = color2
                try await store.updateTag(tag)
                saved = tag
            }
            onDone?(saved)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
