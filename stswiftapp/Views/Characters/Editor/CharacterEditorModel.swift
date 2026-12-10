import SwiftUI
import ImageIO
import UniformTypeIdentifiers

/// A photo the user picked, already upright and capped in size, with its encoded bytes.
nonisolated struct EditorPickedPhoto: Identifiable {
    let id = UUID()
    let image: UIImage
    /// PNG (if the photo has transparency) or JPEG of `image`. Crops refer to its pixels.
    let data: Data

    var pixelSize: CGSize {
        if let cg = image.cgImage { return CGSize(width: cg.width, height: cg.height) }
        return image.size
    }

    /// Decode picked bytes, apply the EXIF orientation and cap the longest side so the
    /// crop (in these pixels) matches the uploaded bytes exactly.
    static func make(from source: Data, maxDimension: Int = 2048) -> EditorPickedPhoto? {
        guard let src = CGImageSourceCreateWithData(source as CFData, nil) else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
        let w = (props?[kCGImagePropertyPixelWidth] as? Int) ?? maxDimension
        let h = (props?[kCGImagePropertyPixelHeight] as? Int) ?? maxDimension
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: min(max(w, h), maxDimension),
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary) else { return nil }
        let image = UIImage(cgImage: cg, scale: 1, orientation: .up)
        let hasAlpha: Bool = {
            switch cg.alphaInfo {
            case .none, .noneSkipFirst, .noneSkipLast: return false
            default: return true
            }
        }()
        guard let data = hasAlpha ? image.pngData() : image.jpegData(compressionQuality: 0.95) else { return nil }
        return EditorPickedPhoto(image: image, data: data)
    }

    /// The part of the photo inside `crop`, for previews.
    func cropped(_ crop: STAvatarCrop) -> UIImage? {
        guard let cg = image.cgImage,
              let part = cg.cropping(to: CGRect(x: crop.x, y: crop.y, width: crop.width, height: crop.height))
        else { return nil }
        return UIImage(cgImage: part, scale: 1, orientation: .up)
    }
}

/// An alternate greeting with a stable identity, so rows keep their state when moved.
struct EditorGreeting: Identifiable, Hashable {
    let id = UUID()
    var text: String
}

/// State and save logic for the character editor.
@MainActor
@Observable
final class CharacterEditorModel {
    enum LoadState: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    let mode: CharacterEditorMode
    private(set) var loadState: LoadState = .loading

    /// Everything except `alternateGreetings`, which lives in `greetings`.
    var draft = STCharacterDraft()
    var greetings: [EditorGreeting] = []
    /// Library tag ids (kept in settings.json, not in the card).
    var libraryTags: [String] = []
    private(set) var photo: EditorPickedPhoto?
    private(set) var crop: STAvatarCrop?

    private(set) var isSaving = false
    var errorMessage: String?

    private var baseline = STCharacterDraft()
    private var baselineGreetings: [String] = []
    private var baselineLibraryTags: [String] = []

    private var card: STCharacterCard?
    private var character: STCharacter?
    /// The avatar file name the character has right now (changes on rename or create).
    private var currentAvatar: String?
    /// Name stored on the server (the file follows it).
    private var serverName = ""

    private let service = STCharacterService.shared
    private let store = CharacterLibraryStore.shared

    init(mode: CharacterEditorMode) {
        self.mode = mode
        if case .edit(let character) = mode {
            self.character = character
            self.currentAvatar = character.avatar
            self.libraryTags = store.tagMap[character.avatar] ?? []
            self.baselineLibraryTags = libraryTags
        } else {
            loadState = .loaded
        }
    }

    var isEditing: Bool { if case .edit = mode { return true } else { return false } }
    var currentAvatarName: String? { currentAvatar }

    // MARK: Loading

    func load() async {
        guard case .edit(let character) = mode else { return }
        loadState = .loading
        do {
            let card = try await service.fetchCard(avatar: character.avatar)
            self.card = card
            apply(card.draft)
            serverName = baseline.name
            loadState = .loaded
        } catch {
            loadState = .failed(error.localizedDescription)
        }
    }

    private func apply(_ full: STCharacterDraft) {
        greetings = full.alternateGreetings.map { EditorGreeting(text: $0) }
        baselineGreetings = full.alternateGreetings
        var rest = full
        rest.alternateGreetings = []
        draft = rest
        baseline = rest
    }

    // MARK: Derived state

    var trimmedName: String { draft.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var isDirty: Bool {
        draft != baseline
            || greetings.map(\.text) != baselineGreetings
            || libraryTags != baselineLibraryTags
            || photo != nil
    }

    var canSave: Bool {
        loadState == .loaded && !isSaving && isDirty && !trimmedName.isEmpty
    }

    /// The draft as it will be sent: trimmed name, no empty greetings.
    var outgoingDraft: STCharacterDraft {
        var out = draft
        out.name = trimmedName
        out.alternateGreetings = greetings.map(\.text).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return out
    }

    // MARK: Photo

    func setPhoto(_ photo: EditorPickedPhoto, crop: STAvatarCrop) {
        self.photo = photo
        self.crop = crop
    }

    func clearPhoto() {
        photo = nil
        crop = nil
    }

    var croppedPreview: UIImage? {
        guard let photo, let crop else { return nil }
        return photo.cropped(crop) ?? photo.image
    }

    // MARK: Greetings

    func addGreeting() { greetings.append(EditorGreeting(text: "")) }

    func moveGreeting(_ id: UUID, by delta: Int) {
        guard let i = greetings.firstIndex(where: { $0.id == id }) else { return }
        let j = i + delta
        guard greetings.indices.contains(j) else { return }
        greetings.swapAt(i, j)
    }

    func deleteGreeting(_ id: UUID) { greetings.removeAll { $0.id == id } }

    // MARK: Card tags

    /// Add tags from a comma-separated string, skipping duplicates.
    func addCardTags(from text: String) {
        for part in text.split(separator: ",") {
            let tag = part.trimmingCharacters(in: .whitespacesAndNewlines)
            if !tag.isEmpty, !draft.tags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
                draft.tags.append(tag)
            }
        }
    }

    // MARK: Save

    /// Saves everything that changed. Returns the avatar file name on success.
    /// Steps already done are not repeated if the user retries after an error.
    func save() async -> String? {
        guard canSave else { return nil }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        let out = outgoingDraft
        do {
            let avatar: String
            if case .edit = mode {
                avatar = try await saveEdit(out)
            } else {
                avatar = try await saveCreate(out)
            }
            await store.refresh()
            return avatar
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    private func saveCreate(_ out: STCharacterDraft) async throws -> String {
        let avatar: String
        if let existing = currentAvatar {
            avatar = existing
        } else {
            avatar = try await service.create(out, avatarImage: photo?.data, crop: crop)
            currentAvatar = avatar
            clearPhoto()
        }
        if libraryTags != baselineLibraryTags {
            try await store.setTags(libraryTags, for: avatar)
            baselineLibraryTags = libraryTags
        }
        return avatar
    }

    private func saveEdit(_ out: STCharacterDraft) async throws -> String {
        guard let card, var avatar = currentAvatar else { throw STCharacterService.ServiceError.server("The character isn't loaded.") }
        var editedBaseline = out
        editedBaseline.alternateGreetings = []
        let changedFields = editedBaseline != baseline || out.alternateGreetings != baselineGreetings.filter {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        if changedFields {
            try await service.edit(card, with: out)
            baseline = editedBaseline
            baselineGreetings = out.alternateGreetings
            // The editor now shows what was saved.
            draft = editedBaseline
            greetings = out.alternateGreetings.map { EditorGreeting(text: $0) }
        }
        if let photo {
            try await service.updateAvatar(avatar: avatar, image: photo.data, crop: crop)
            clearPhoto()
        }
        if out.name != serverName, let character {
            // Like SillyTavern, the file and chats follow the new name.
            let renamed = try await store.rename(character, to: out.name)
            avatar = renamed
            currentAvatar = renamed
            serverName = out.name
            if let updated = try? await service.fetchCard(avatar: renamed) { self.card = updated }
            if let updated = store.character(avatar: renamed) { self.character = updated }
        }
        if libraryTags != baselineLibraryTags {
            try await store.setTags(libraryTags, for: avatar)
            baselineLibraryTags = libraryTags
        }
        return avatar
    }
}
