import Foundation
import CoreGraphics
import Testing
@testable import stswiftapp

@MainActor
struct EditorTokenEstimateTests {
    @Test func emptyTextIsZeroTokens() {
        #expect(CharacterTokenEstimate.tokens(in: "") == 0)
    }

    @Test func roundsUp() {
        #expect(CharacterTokenEstimate.tokens(in: "a") == 1)
        // 67 characters / 3.35 = 20 exactly
        #expect(CharacterTokenEstimate.tokens(in: String(repeating: "a", count: 67)) == 20)
        #expect(CharacterTokenEstimate.tokens(in: String(repeating: "a", count: 68)) == 21)
    }

    @Test func permanentTotalCountsOnlyPermanentFields() {
        var draft = STCharacterDraft()
        draft.description = String(repeating: "a", count: 67)      // 20
        draft.personality = "a"                                    // 1
        draft.scenario = "a"                                       // 1
        draft.firstMes = "a"                                       // 1
        draft.mesExample = "a"                                     // 1
        draft.systemPrompt = "a"                                   // 1
        draft.postHistoryInstructions = "a"                        // 1
        draft.creatorNotes = String(repeating: "a", count: 1000)   // not counted
        draft.depthPrompt = String(repeating: "a", count: 1000)    // not counted
        #expect(CharacterTokenEstimate.permanentTokens(draft) == 26)
    }

    @Test func labelPluralization() {
        #expect(CharacterTokenEstimate.label(1) == "≈ 1 token")
        #expect(CharacterTokenEstimate.label(12) == "≈ 12 tokens")
    }
}

@MainActor
struct EditorCropMathTests {
    private let landscape = CGSize(width: 2000, height: 1000)
    private let portrait = CGSize(width: 1000, height: 2000)

    @Test func defaultCropIsCenteredSquare() {
        let crop = AvatarCropMath.crop(imageSize: landscape, frameSide: 300, zoom: 1, offset: .zero)
        #expect(crop.width == 1000 && crop.height == 1000)
        #expect(crop.x == 500 && crop.y == 0)
        let tall = AvatarCropMath.crop(imageSize: portrait, frameSide: 300, zoom: 1, offset: .zero)
        #expect(tall.x == 0 && tall.y == 500 && tall.width == 1000)
    }

    @Test func zoomShrinksCrop() {
        let crop = AvatarCropMath.crop(imageSize: landscape, frameSide: 300, zoom: 2, offset: .zero)
        #expect(crop.width == 500 && crop.height == 500)
        #expect(crop.x == 750 && crop.y == 250)
    }

    @Test func draggingRightShowsLeftPartOfImage() {
        // scale = 0.3; image shown 600x300; dragging 100pt right moves the crop left by 100/0.3 px.
        let crop = AvatarCropMath.crop(imageSize: landscape, frameSide: 300, zoom: 1, offset: CGSize(width: 100, height: 0))
        #expect(crop.x == 167)
        #expect(crop.width == 1000)
    }

    @Test func offsetIsClampedToImageEdges() {
        let far = AvatarCropMath.crop(imageSize: landscape, frameSide: 300, zoom: 1, offset: CGSize(width: 5000, height: 5000))
        #expect(far.x == 0 && far.y == 0)
        let farNegative = AvatarCropMath.crop(imageSize: landscape, frameSide: 300, zoom: 1, offset: CGSize(width: -5000, height: -5000))
        #expect(farNegative.x == 1000 && farNegative.y == 0)
    }

    @Test func zoomBelowOneIsTreatedAsOne() {
        let crop = AvatarCropMath.crop(imageSize: landscape, frameSide: 300, zoom: 0.5, offset: .zero)
        #expect(crop.width == 1000)
    }

    @Test func cropAlwaysStaysInsideImage() {
        for zoom in stride(from: 1.0, through: 6.0, by: 0.7) {
            for dx in stride(from: -400.0, through: 400.0, by: 130) {
                for dy in stride(from: -400.0, through: 400.0, by: 130) {
                    let size = CGSize(width: 1234, height: 987)
                    let c = AvatarCropMath.crop(imageSize: size, frameSide: 280, zoom: CGFloat(zoom),
                                                offset: CGSize(width: dx, height: dy))
                    #expect(c.x >= 0 && c.y >= 0)
                    #expect(c.x + c.width <= 1234 && c.y + c.height <= 987)
                    #expect(c.width == c.height && c.width > 0)
                }
            }
        }
    }

    @Test func squareImageFullFrame() {
        let crop = AvatarCropMath.crop(imageSize: CGSize(width: 512, height: 512), frameSide: 256, zoom: 1, offset: .zero)
        #expect(crop == STAvatarCrop(x: 0, y: 0, width: 512, height: 512))
    }
}

@MainActor
struct EditorModelTests {
    @Test func dirtyAndSaveRules() {
        let model = CharacterEditorModel(mode: .create)
        #expect(!model.isDirty)
        #expect(!model.canSave)
        model.draft.name = "   "
        #expect(model.isDirty)
        #expect(!model.canSave)
        model.draft.name = " Alice "
        #expect(model.canSave)
        #expect(model.outgoingDraft.name == "Alice")
    }

    @Test func emptyGreetingsAreDropped() {
        let model = CharacterEditorModel(mode: .create)
        model.draft.name = "A"
        model.addGreeting(); model.addGreeting(); model.addGreeting()
        model.greetings[0].text = "Hi"
        model.greetings[1].text = "  \n"
        model.greetings[2].text = "Hello"
        #expect(model.outgoingDraft.alternateGreetings == ["Hi", "Hello"])
    }

    @Test func greetingsMoveAndDelete() {
        let model = CharacterEditorModel(mode: .create)
        for t in ["a", "b", "c"] { model.addGreeting(); model.greetings[model.greetings.count - 1].text = t }
        let first = model.greetings[0].id
        model.moveGreeting(first, by: 1)
        #expect(model.greetings.map(\.text) == ["b", "a", "c"])
        model.moveGreeting(first, by: 5)
        #expect(model.greetings.map(\.text) == ["b", "a", "c"])
        model.deleteGreeting(first)
        #expect(model.greetings.map(\.text) == ["b", "c"])
    }

    @Test func cardTagsAreSplitAndDeduplicated() {
        let model = CharacterEditorModel(mode: .create)
        model.draft.tags = ["Fantasy"]
        model.addCardTags(from: "fantasy, elf ,, Elf, sci-fi")
        #expect(model.draft.tags == ["Fantasy", "elf", "sci-fi"])
    }
}
