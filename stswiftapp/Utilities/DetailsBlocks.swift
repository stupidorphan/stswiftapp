import SwiftUI
import Foundation

// MARK: - Parsing

/// A piece of a message: markdown text, or a `<details>` block holding more pieces.
indirect enum MessageSegment: Equatable {
    case text(String)
    case details(summary: String?, body: [MessageSegment], isOpen: Bool)
}

/// Splits message text on HTML `<details>` / `<summary>` tags, as SillyTavern renders them.
/// Blocks can nest; a block that is never closed (for example mid-stream) runs to the end of
/// the text. Tags inside fenced or inline code are left as text.
enum DetailsParser {
    private static let tagPattern = try! NSRegularExpression(
        pattern: #"<details(\s[^>]*)?>|</details\s*>"#, options: [.caseInsensitive])
    private static let summaryPattern = try! NSRegularExpression(
        pattern: #"^\s*<summary(?:\s[^>]*)?>(.*?)</summary\s*>"#,
        options: [.caseInsensitive, .dotMatchesLineSeparators])
    private static let codePattern = try! NSRegularExpression(
        pattern: #"```[\s\S]*?(?:```|$)|~~~[\s\S]*?(?:~~~|$)|`[^`\n]*`"#)

    /// Quick check, so plain messages skip parsing.
    static func containsDetails(_ text: String) -> Bool {
        text.range(of: "<details", options: .caseInsensitive) != nil
    }

    static func segments(_ text: String) -> [MessageSegment] {
        guard containsDetails(text) else { return text.isEmpty ? [] : [.text(text)] }
        let ns = text as NSString
        let all = NSRange(location: 0, length: ns.length)
        let code = codePattern.matches(in: text, range: all).map(\.range)
        let tags = tagPattern.matches(in: text, range: all).filter { tag in
            !code.contains { NSIntersectionRange($0, tag.range).length > 0 }
        }

        struct Frame { var pieces: [MessageSegment] = []; var isOpen = false }
        var stack = [Frame()]
        var position = 0

        func addText(upTo end: Int) {
            guard end > position else { return }
            let piece = ns.substring(with: NSRange(location: position, length: end - position))
            stack[stack.count - 1].pieces.append(.text(piece))
        }
        func closeTop() {
            let frame = stack.removeLast()
            stack[stack.count - 1].pieces.append(makeDetails(frame.pieces, isOpen: frame.isOpen))
        }

        for tag in tags {
            addText(upTo: tag.range.location)
            position = tag.range.location + tag.range.length
            let token = ns.substring(with: tag.range)
            if token.hasPrefix("</") {
                if stack.count > 1 { closeTop() } // a stray closing tag is dropped
            } else {
                let attributes = tag.range(at: 1).location == NSNotFound ? "" : ns.substring(with: tag.range(at: 1))
                let isOpen = attributes.range(of: #"\bopen\b"#, options: [.regularExpression, .caseInsensitive]) != nil
                stack.append(Frame(isOpen: isOpen))
            }
        }
        addText(upTo: ns.length)
        while stack.count > 1 { closeTop() }
        return tidy(stack[0].pieces)
    }

    /// Builds a details block, taking a leading `<summary>` out of its first text piece.
    private static func makeDetails(_ pieces: [MessageSegment], isOpen: Bool) -> MessageSegment {
        var pieces = pieces
        var summary: String?
        if case .text(let first)? = pieces.first {
            let ns = first as NSString
            if let match = summaryPattern.firstMatch(in: first, range: NSRange(location: 0, length: ns.length)) {
                let title = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                summary = title.isEmpty ? nil : title
                pieces[0] = .text(ns.substring(from: match.range.location + match.range.length))
            }
        }
        return .details(summary: summary, body: tidy(pieces), isOpen: isOpen)
    }

    /// Trims blank lines around text pieces and drops the ones left empty.
    private static func tidy(_ pieces: [MessageSegment]) -> [MessageSegment] {
        pieces.compactMap { piece in
            guard case .text(let text) = piece else { return piece }
            let trimmed = text.trimmingCharacters(in: .newlines)
            return trimmed.trimmingCharacters(in: .whitespaces).isEmpty ? nil : .text(trimmed)
        }
    }
}

// MARK: - Views

/// Renders message pieces in order: markdown text and collapsible details blocks.
struct MessageSegmentsView: View {
    let segments: [MessageSegment]
    let quoteColor: Color
    var italicColor: UIColor? = .secondaryLabel
    let characterName: String
    let userName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                switch segment {
                case .text(let text):
                    markdown(text)
                case .details(let summary, let body, let isOpen):
                    DetailsBlockView(isExpanded: isOpen) {
                        if let summary { markdown(summary) } else { Text("Details") }
                    } content: {
                        // AnyView breaks the recursive view type.
                        AnyView(MessageSegmentsView(segments: body, quoteColor: quoteColor, italicColor: italicColor,
                                                    characterName: characterName, userName: userName))
                    }
                }
            }
        }
    }

    private func markdown(_ text: String) -> some View {
        Text(MarkdownRenderer.render(text, quoteColor: quoteColor, italicColor: italicColor,
                                     characterName: characterName, userName: userName))
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A tappable summary row with a chevron that shows or hides its content.
struct DetailsBlockView<Label: View, Content: View>: View {
    @State private var isExpanded: Bool
    private let label: Label
    private let content: Content

    init(isExpanded: Bool, @ViewBuilder label: () -> Label, @ViewBuilder content: () -> Content) {
        _isExpanded = State(initialValue: isExpanded)
        self.label = label()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.snappy(duration: 0.2)) { isExpanded.toggle() }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    label.fontWeight(.semibold)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            .accessibilityHint("Shows or hides the details")

            if isExpanded {
                content
                    .padding(.leading, 18)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10).fill(.foreground.opacity(0.08)))
    }
}
