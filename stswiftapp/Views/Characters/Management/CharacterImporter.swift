import Foundation
import Observation

/// One row in the import results list.
struct CharacterImportItem: Identifiable {
    enum Status: Equatable {
        case waiting
        case running
        /// `name` is the imported character's name; `note` is an optional warning.
        case success(name: String, note: String?)
        case failure(String)
    }

    let id = UUID()
    let title: String
    var status: Status
}

/// Runs imports one at a time and keeps the per-item results for `CharacterImportView`.
@MainActor
@Observable
final class CharacterImporter {
    var items: [CharacterImportItem] = []
    var isRunning = false

    @ObservationIgnored private let service = STCharacterService.shared
    @ObservationIgnored private let store = CharacterLibraryStore.shared

    var hasResults: Bool { !items.isEmpty }
    var successCount: Int {
        items.filter { if case .success = $0.status { return true } else { return false } }.count
    }

    // MARK: Files

    func importFiles(_ urls: [URL], addTags: Bool) async {
        guard !isRunning, !urls.isEmpty else { return }
        let ids = urls.map { add(title: $0.lastPathComponent) }
        isRunning = true
        for (url, id) in zip(urls, ids) {
            setStatus(id, .running)
            do {
                guard let fileType = CharacterManagementLogic.importFileType(forFileName: url.lastPathComponent) else {
                    throw ImportError.message("Unsupported file type. Use PNG, JSON, CHARX, YAML or BYAF.")
                }
                let data = try await Self.readFile(url)
                setStatus(id, try await importData(data, fileName: url.lastPathComponent, fileType: fileType, addTags: addTags))
            } catch {
                setStatus(id, .failure(error.localizedDescription))
            }
        }
        await finish()
    }

    // MARK: URLs

    func importURLs(from text: String, addTags: Bool) async {
        guard !isRunning else { return }
        let parsed = CharacterManagementLogic.parseURLList(text)
        guard !parsed.valid.isEmpty || !parsed.invalid.isEmpty else { return }
        for line in parsed.invalid {
            items.append(CharacterImportItem(title: line, status: .failure("This isn't a web address (http or https).")))
        }
        let ids = parsed.valid.map { add(title: $0) }
        isRunning = true
        for (url, id) in zip(parsed.valid, ids) {
            setStatus(id, .running)
            do {
                let file = try await service.download(fromURL: url)
                if file.contentKind == "lorebook" {
                    throw ImportError.message("This is a lorebook. Import it from World Info.")
                }
                let fileType = file.fileType.lowercased()
                setStatus(id, try await importData(file.data, fileName: file.fileName, fileType: fileType, addTags: addTags))
            } catch {
                setStatus(id, .failure(error.localizedDescription))
            }
        }
        await finish()
    }

    // MARK: Private

    private enum ImportError: LocalizedError {
        case message(String)
        var errorDescription: String? {
            switch self { case .message(let m): return m }
        }
    }

    private func importData(_ data: Data, fileName: String, fileType: String, addTags: Bool) async throws -> CharacterImportItem.Status {
        let avatar = try await service.importFile(data, fileName: fileName, fileType: fileType)
        var name = (avatar as NSString).deletingPathExtension
        var note: String?
        // The card gives the display name and, optionally, the tags to add.
        if let card = try? await service.fetchCard(avatar: avatar) {
            let draft = card.draft
            if !draft.name.isEmpty { name = draft.name }
            if addTags, !draft.tags.isEmpty {
                do {
                    try await addCardTags(draft.tags, to: avatar)
                } catch {
                    note = "Imported, but the tags couldn't be added."
                }
            }
        } else if addTags {
            note = "Imported, but the tags couldn't be added."
        }
        return .success(name: name, note: note)
    }

    /// Match each card tag to a library tag by name, creating missing ones, then assign them.
    private func addCardTags(_ cardTags: [String], to avatar: String) async throws {
        var ids: [String] = []
        for raw in cardTags {
            let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let tag: STTag
            if let match = CharacterManagementLogic.matchingTag(named: name, in: store.tags) {
                tag = match
            } else {
                tag = try await store.createTag(name: name)
            }
            if !ids.contains(tag.id) { ids.append(tag.id) }
        }
        for id in ids { try await store.addTag(id, to: [avatar]) }
    }

    private func finish() async {
        await store.refresh()
        isRunning = false
    }

    private func add(title: String) -> UUID {
        let item = CharacterImportItem(title: title, status: .waiting)
        items.append(item)
        return item.id
    }

    private func setStatus(_ id: UUID, _ status: CharacterImportItem.Status) {
        if let index = items.firstIndex(where: { $0.id == id }) { items[index].status = status }
    }

    /// Read a file picked with `.fileImporter`, handling its security scope.
    private nonisolated static func readFile(_ url: URL) async throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try await Task.detached { try Data(contentsOf: url) }.value
    }
}
