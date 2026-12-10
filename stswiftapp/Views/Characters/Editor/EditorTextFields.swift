import SwiftUI

/// "≈ N tokens" caption for a text.
struct EditorTokenLabel: View {
    let text: String
    var body: some View {
        Text(CharacterTokenEstimate.label(CharacterTokenEstimate.tokens(in: text)))
            .font(.caption)
            .foregroundStyle(.secondary)
            .monospacedDigit()
    }
}

/// A multi-line field for long card text: a few lines inline, plus a button that
/// opens a full-screen editor.
struct EditorLongTextField: View {
    let title: String
    @Binding var text: String
    var placeholder: String = ""
    var hint: String? = nil
    var showsTokens = true

    @State private var showFullScreen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.subheadline.weight(.medium))
                Spacer()
                Button {
                    showFullScreen = true
                } label: {
                    Label("Open full screen editor", systemImage: "arrow.up.left.and.arrow.down.right")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Edit \(title) full screen")
            }
            TextField(placeholder, text: $text, axis: .vertical)
                .lineLimit(3...6)
            if showsTokens || hint != nil {
                HStack(alignment: .firstTextBaseline) {
                    if showsTokens { EditorTokenLabel(text: text) }
                    Spacer()
                    if let hint {
                        Text(hint).font(.caption).foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                    }
                }
            }
        }
        .navigationDestination(isPresented: $showFullScreen) {
            EditorFullScreenTextView(title: title, text: $text, hint: hint)
        }
    }
}

/// Pushed editor with room to write, a character count and a token estimate.
struct EditorFullScreenTextView: View {
    let title: String
    @Binding var text: String
    var hint: String? = nil

    var body: some View {
        TextEditor(text: $text)
            .font(.body)
            .padding(.horizontal, 12)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("\(text.count) characters")
                        Text("·")
                        EditorTokenLabel(text: text)
                    }
                    Text(hint ?? "You can use {{char}} and {{user}}; they're replaced in chats.")
                        .foregroundStyle(.secondary)
                }
                .font(.caption)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.vertical, 8)
                .background(.bar)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                }
            }
    }
}

/// Lays out children left to right, wrapping onto new lines.
struct EditorFlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(width: bounds.width, subviews: subviews)
        for (index, origin) in result.origins.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (size: CGSize, origins: [CGPoint]) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0; y += rowHeight + spacing; rowHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            maxX = max(maxX, x - spacing)
        }
        return (CGSize(width: maxX, height: y + rowHeight), origins)
    }
}
