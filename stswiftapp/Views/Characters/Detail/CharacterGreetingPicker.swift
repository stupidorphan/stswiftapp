import SwiftUI

/// Sheet for choosing which greeting a new chat opens with.
struct CharacterGreetingPicker: View {
    let characterName: String
    let userName: String
    let options: [CharacterProfileInfo.GreetingOption]
    let onSelect: (Int) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(options) { option in
                Button {
                    dismiss()
                    onSelect(option.index)
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(option.label)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.tint)
                        if option.text.isEmpty {
                            Text("Empty")
                                .font(.footnote)
                                .foregroundStyle(.tertiary)
                        } else {
                            MarkdownText(text: option.text, characterName: characterName, userName: userName)
                                .font(.footnote)
                                .foregroundStyle(.primary)
                                .lineLimit(8)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .navigationTitle("Choose a greeting")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
