import SwiftUI

// MARK: - CSS colors

/// An RGBA color parsed from a CSS string. Components are 0...1.
struct CSSColor: Equatable {
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double = 1

    /// Parses "#rgb", "#rgba", "#rrggbb", "#rrggbbaa", "rgb(r, g, b)" and "rgba(r, g, b, a)".
    init?(css: String) {
        let text = css.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !text.isEmpty else { return nil }
        if text.hasPrefix("#") {
            guard let parsed = Self.parseHex(String(text.dropFirst())) else { return nil }
            self = parsed
        } else if text.hasPrefix("rgb") {
            guard let parsed = Self.parseFunction(text) else { return nil }
            self = parsed
        } else {
            return nil
        }
    }

    init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red; self.green = green; self.blue = blue; self.alpha = alpha
    }

    /// "#rrggbb", or "#rrggbbaa" when alpha is below 1.
    var hex: String {
        func byte(_ v: Double) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        let base = String(format: "#%02x%02x%02x", byte(red), byte(green), byte(blue))
        return alpha < 1 ? base + String(format: "%02x", byte(alpha)) : base
    }

    /// True when black text reads better than white on this color.
    var prefersDarkText: Bool {
        0.299 * red + 0.587 * green + 0.114 * blue > 0.6
    }

    private static func parseHex(_ digits: String) -> CSSColor? {
        guard digits.allSatisfy(\.isHexDigit) else { return nil }
        let chars = Array(digits)
        func value(_ s: String) -> Double? { UInt8(s, radix: 16).map { Double($0) / 255 } }
        switch chars.count {
        case 3, 4:
            let parts = chars.map { value(String([$0, $0])) }
            guard let r = parts[0], let g = parts[1], let b = parts[2] else { return nil }
            return CSSColor(red: r, green: g, blue: b, alpha: parts.count == 4 ? (parts[3] ?? 1) : 1)
        case 6, 8:
            let parts = stride(from: 0, to: chars.count, by: 2).map { value(String(chars[$0...$0 + 1])) }
            guard let r = parts[0], let g = parts[1], let b = parts[2] else { return nil }
            return CSSColor(red: r, green: g, blue: b, alpha: parts.count == 4 ? (parts[3] ?? 1) : 1)
        default:
            return nil
        }
    }

    private static func parseFunction(_ text: String) -> CSSColor? {
        guard let open = text.firstIndex(of: "("), text.hasSuffix(")") else { return nil }
        let name = text[..<open].trimmingCharacters(in: .whitespaces)
        guard name == "rgb" || name == "rgba" else { return nil }
        let inner = text[text.index(after: open)..<text.index(before: text.endIndex)]
        let parts = inner.split(whereSeparator: { $0 == "," || $0 == " " || $0 == "/" }).map(String.init)
        guard parts.count == 3 || parts.count == 4 else { return nil }

        func channel(_ s: String) -> Double? {
            if s.hasSuffix("%") { return Double(s.dropLast()).map { min(max($0 / 100, 0), 1) } }
            return Double(s).map { min(max($0 / 255, 0), 1) }
        }
        func alpha(_ s: String) -> Double? {
            if s.hasSuffix("%") { return Double(s.dropLast()).map { min(max($0 / 100, 0), 1) } }
            return Double(s).map { min(max($0, 0), 1) }
        }
        guard let r = channel(parts[0]), let g = channel(parts[1]), let b = channel(parts[2]) else { return nil }
        if parts.count == 4 {
            guard let a = alpha(parts[3]) else { return nil }
            return CSSColor(red: r, green: g, blue: b, alpha: a)
        }
        return CSSColor(red: r, green: g, blue: b)
    }
}

extension Color {
    /// Parse a CSS color as stored by SillyTavern ("#rgb", "#rrggbb", "#rrggbbaa",
    /// "rgb()/rgba()"). Returns nil for empty or unknown values.
    init?(css: String) {
        guard let c = CSSColor(css: css) else { return nil }
        self = Color(.sRGB, red: c.red, green: c.green, blue: c.blue, opacity: c.alpha)
    }

    /// This color as a CSS hex string ("#rrggbb" or "#rrggbbaa").
    var cssHex: String {
        let ui = UIColor(self).resolvedColor(with: UITraitCollection.current)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return CSSColor(red: r, green: g, blue: b, alpha: a).hex
    }
}

// MARK: - Chip

/// A small colored capsule showing a library tag. Owned by the Library work area.
struct TagChip: View {
    let tag: STTag

    var body: some View {
        Text(tag.name)
            .font(.caption2)
            .lineLimit(1)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(background))
            .foregroundStyle(foreground)
    }

    private var background: Color {
        Color(css: tag.color) ?? Color(.systemGray5)
    }

    private var foreground: Color {
        if let text = Color(css: tag.color2) { return text }
        // No text color: pick one that reads on a custom background, else follow the system.
        if let bg = CSSColor(css: tag.color), bg.alpha >= 0.5 {
            return bg.prefersDarkText ? .black : .white
        }
        return .primary
    }
}
