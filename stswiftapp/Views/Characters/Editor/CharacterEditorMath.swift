import CoreGraphics
import Foundation

/// Rough token estimates for character fields. SillyTavern uses the model's real
/// tokenizer; this is a quick local approximation.
enum CharacterTokenEstimate {
    static let charactersPerToken = 3.35

    static func tokens(in text: String) -> Int {
        guard !text.isEmpty else { return 0 }
        return Int((Double(text.unicodeScalars.count) / charactersPerToken).rounded(.up))
    }

    /// Fields SillyTavern sends with every prompt: description, personality, scenario,
    /// first message, example dialogue, main prompt and post-history instructions.
    static func permanentTokens(_ draft: STCharacterDraft) -> Int {
        [draft.description, draft.personality, draft.scenario, draft.firstMes,
         draft.mesExample, draft.systemPrompt, draft.postHistoryInstructions]
            .reduce(0) { $0 + tokens(in: $1) }
    }

    static func label(_ tokens: Int) -> String {
        "≈ \(tokens) token\(tokens == 1 ? "" : "s")"
    }
}

/// Square-crop geometry. The image is shown scaled to fill a square frame
/// (`baseScale` = frame / shorter side), then multiplied by `zoom` (>= 1) and shifted
/// by `offset` (screen points, from the centered position).
enum AvatarCropMath {
    static func baseScale(imageSize: CGSize, frameSide: CGFloat) -> CGFloat {
        let shorter = min(imageSize.width, imageSize.height)
        return shorter > 0 ? frameSide / shorter : 1
    }

    /// Keep the image covering the whole frame.
    static func clampedOffset(_ offset: CGSize, imageSize: CGSize, frameSide: CGFloat, zoom: CGFloat) -> CGSize {
        let scale = baseScale(imageSize: imageSize, frameSide: frameSide) * zoom
        let maxX = max(0, (imageSize.width * scale - frameSide) / 2)
        let maxY = max(0, (imageSize.height * scale - frameSide) / 2)
        return CGSize(width: min(max(offset.width, -maxX), maxX),
                      height: min(max(offset.height, -maxY), maxY))
    }

    /// The visible square in source pixels.
    static func crop(imageSize: CGSize, frameSide: CGFloat, zoom: CGFloat, offset: CGSize) -> STAvatarCrop {
        let zoom = max(zoom, 1)
        let scale = baseScale(imageSize: imageSize, frameSide: frameSide) * zoom
        guard scale > 0, imageSize.width > 0, imageSize.height > 0 else {
            return STAvatarCrop(x: 0, y: 0, width: Int(imageSize.width), height: Int(imageSize.height))
        }
        let offset = clampedOffset(offset, imageSize: imageSize, frameSide: frameSide, zoom: zoom)
        let side = min(frameSide / scale, min(imageSize.width, imageSize.height))
        // Top-left of the frame inside the displayed image, divided back to pixels.
        let x = (imageSize.width * scale - frameSide) / 2 - offset.width
        let y = (imageSize.height * scale - frameSide) / 2 - offset.height
        let sidePx = max(1, Int(side.rounded()))
        let xPx = min(max(0, Int((x / scale).rounded())), max(0, Int(imageSize.width) - sidePx))
        let yPx = min(max(0, Int((y / scale).rounded())), max(0, Int(imageSize.height) - sidePx))
        return STAvatarCrop(x: xPx, y: yPx, width: sidePx, height: sidePx)
    }
}
