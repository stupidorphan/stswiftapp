import SwiftUI

// MARK: - Collapsible Section

struct CollapsibleTextSection: View {
    let title: String
    let text: String
    @Binding var expanded: Bool

    private let previewLines = 3

    var body: some View {
        if text.isEmpty { EmptyView() } else {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.secondary)

                Text(text)
                    .font(.body)
                    .lineLimit(expanded ? nil : previewLines)

                if textHasMore {
                    Button(expanded ? "Show less" : "Show more") {
                        withAnimation { expanded.toggle() }
                    }
                    .font(.caption)
                    .foregroundStyle(.blue)
                }
            }
        }
    }

    private var textHasMore: Bool {
        let lines = text.components(separatedBy: "\n")
        if lines.count > previewLines { return true }
        // Rough char count
        return text.count > previewLines * 80
    }
}

struct TextEditorWithPlaceholder: View {
    @Binding var text: String
    let placeholder: String
    var body: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(placeholder)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 8)
                    .padding(.leading, 4)
            }
            TextEditor(text: $text)
        }
    }
}
