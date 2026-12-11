import SwiftUI
import Observation

/// Persists the user's preferred quote text color to UserDefaults.
/// SillyTavern has no server endpoint for this, so it stays client-side.
@Observable
final class QuoteColorSettings {
    static let shared = QuoteColorSettings()

    private let defaultsKey = "st_quote_color"

    /// The color applied to quoted text (default: system blue).
    var quoteColor: Color {
        didSet { save() }
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let uiColor = try? NSKeyedUnarchiver.unarchivedObject(ofClass: UIColor.self, from: data) {
            quoteColor = Color(uiColor: uiColor)
        } else {
            quoteColor = .blue
        }
    }

    private func save() {
        let uiColor = UIColor(quoteColor)
        if let data = try? NSKeyedArchiver.archivedData(withRootObject: uiColor, requiringSecureCoding: false) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }
}

// MARK: - Contrast

/// sRGB colour maths for keeping text readable on a coloured background (WCAG contrast).
struct RGBColor: Equatable {
    var red: Double, green: Double, blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = red; self.green = green; self.blue = blue
    }

    init(_ resolved: Color.Resolved) {
        self.init(red: Double(resolved.red), green: Double(resolved.green), blue: Double(resolved.blue))
    }

    static let white = RGBColor(red: 1, green: 1, blue: 1)
    static let black = RGBColor(red: 0, green: 0, blue: 0)

    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }

    /// WCAG relative luminance, 0 (black) to 1 (white).
    var luminance: Double {
        func channel(_ c: Double) -> Double {
            let c = min(max(c, 0), 1)
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(red) + 0.7152 * channel(green) + 0.0722 * channel(blue)
    }

    /// WCAG contrast ratio, 1 (same) to 21 (black on white).
    func contrast(with other: RGBColor) -> Double {
        let (a, b) = (luminance, other.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    func mixed(with other: RGBColor, amount t: Double) -> RGBColor {
        RGBColor(red: red + (other.red - red) * t,
                 green: green + (other.green - green) * t,
                 blue: blue + (other.blue - blue) * t)
    }

    /// This colour, mixed toward `target` just enough to reach `minimum` contrast with
    /// `background`, so it keeps its hue where it can. Without a target it moves toward
    /// white or black, whichever contrasts more with the background.
    func readable(on background: RGBColor, toward target: RGBColor? = nil, minimum: Double = 3) -> RGBColor {
        guard contrast(with: background) < minimum else { return self }
        let target = target ?? (background.contrast(with: .white) >= background.contrast(with: .black) ? .white : .black)
        for step in 1...20 {
            let candidate = mixed(with: target, amount: Double(step) / 20)
            if candidate.contrast(with: background) >= minimum { return candidate }
        }
        return target
    }
}
