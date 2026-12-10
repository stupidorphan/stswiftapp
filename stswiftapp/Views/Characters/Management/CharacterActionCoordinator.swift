import SwiftUI
import Observation

enum CharacterExportFormat: String, CaseIterable, Identifiable {
    case png, json
    var id: String { rawValue }
}

/// Character actions shared by the library and profile screens: rename, delete,
/// duplicate, export and import. Views call these methods; the alerts, sheets and
/// progress live in `.characterActionHost(_:)`, attached once per screen.
/// Owned by the Management work area.
@MainActor
@Observable
final class CharacterActionCoordinator {
    var errorMessage: String?
    var isWorking = false

    /// Called with the old avatar file name after a character is deleted or renamed,
    /// so a screen showing it can close or update.
    var onCharacterRemoved: ((String) -> Void)?

    // State driving the host's UI.
    var renameTarget: STCharacter?
    var renameText = ""
    var deleteTarget: STCharacter?
    var noticeMessage: String?
    var shareItem: CharacterShareItem?
    var isShowingImport = false

    @ObservationIgnored private var exportedFileURL: URL?
    @ObservationIgnored private let store = CharacterLibraryStore.shared
    @ObservationIgnored private let service = STCharacterService.shared

    // MARK: Entry points (set state or start work)

    func rename(_ character: STCharacter) {
        guard !isWorking else { return }
        renameText = character.name
        renameTarget = character
    }

    func delete(_ character: STCharacter) {
        guard !isWorking else { return }
        deleteTarget = character
    }

    func duplicate(_ character: STCharacter) {
        guard !isWorking else { return }
        Task { await performDuplicate(character) }
    }

    func export(_ character: STCharacter, format: CharacterExportFormat) {
        guard !isWorking else { return }
        Task { await performExport(character, format: format) }
    }

    func presentImport() {
        isShowingImport = true
    }

    // MARK: Work

    func performRename(_ character: STCharacter, to newName: String) async {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != character.name else { return }
        await run {
            try await store.rename(character, to: name)
            onCharacterRemoved?(character.avatar)
        }
    }

    func performDelete(_ character: STCharacter, deleteChats: Bool) async {
        await run {
            try await store.delete(character, deleteChats: deleteChats)
            onCharacterRemoved?(character.avatar)
        }
    }

    private func performDuplicate(_ character: STCharacter) async {
        await run {
            try await store.duplicate(character)
            noticeMessage = "\(character.name) was duplicated."
        }
    }

    private func performExport(_ character: STCharacter, format: CharacterExportFormat) async {
        await run {
            let data = try await service.export(avatar: character.avatar, format: format.rawValue)
            // A fresh folder per export keeps the file name clean and avoids clashes.
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent(
                CharacterManagementLogic.exportFileName(forCharacterNamed: character.name, format: format.rawValue)
            )
            try data.write(to: url, options: .atomic)
            removeExportedFile()
            exportedFileURL = url
            shareItem = CharacterShareItem(url: url)
        }
    }

    /// Runs `work` with the progress overlay showing and reports any failure.
    private func run(_ work: () async throws -> Void) async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await work()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Deletes the exported temp file (and its folder). Called when the share sheet closes.
    func removeExportedFile() {
        guard let url = exportedFileURL else { return }
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
        exportedFileURL = nil
    }
}

/// Menu items for one character (Duplicate, Export, Rename, Delete). Use inside a
/// `Menu` or `.contextMenu`.
struct CharacterActionsMenuContent: View {
    let character: STCharacter
    let coordinator: CharacterActionCoordinator

    var body: some View {
        Button { coordinator.duplicate(character) } label: {
            Label("Duplicate", systemImage: "plus.square.on.square")
        }
        Menu {
            Button { coordinator.export(character, format: .png) } label: {
                Label("Export as PNG", systemImage: "photo")
            }
            Button { coordinator.export(character, format: .json) } label: {
                Label("Export as JSON", systemImage: "curlybraces")
            }
        } label: {
            Label("Export", systemImage: "square.and.arrow.up")
        }
        Button { coordinator.rename(character) } label: {
            Label("Rename…", systemImage: "pencil")
        }
        Button(role: .destructive) { coordinator.delete(character) } label: {
            Label("Delete…", systemImage: "trash")
        }
    }
}

extension View {
    /// Hosts the alerts, sheets and progress for a `CharacterActionCoordinator`.
    func characterActionHost(_ coordinator: CharacterActionCoordinator) -> some View {
        modifier(CharacterActionHost(coordinator: coordinator))
    }
}

private struct CharacterActionHost: ViewModifier {
    @Bindable var coordinator: CharacterActionCoordinator

    func body(content: Content) -> some View {
        content
            .overlay {
                if coordinator.isWorking {
                    ZStack {
                        Color.black.opacity(0.15).ignoresSafeArea()
                        ProgressView()
                            .controlSize(.large)
                            .padding(24)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                    }
                    .transition(.opacity)
                }
            }
            .animation(.default, value: coordinator.isWorking)
            .alert("Rename character", isPresented: renameBinding, presenting: coordinator.renameTarget) { character in
                TextField("Name", text: $coordinator.renameText)
                Button("Cancel", role: .cancel) {}
                Button("Rename") {
                    let name = coordinator.renameText
                    Task { await coordinator.performRename(character, to: name) }
                }
                .disabled(coordinator.renameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } message: { _ in
                Text("The character's file is renamed too. Its chats move with it.")
            }
            .confirmationDialog(
                deleteTitle, isPresented: deleteBinding, titleVisibility: .visible, presenting: coordinator.deleteTarget
            ) { character in
                Button("Delete character and chats", role: .destructive) {
                    Task { await coordinator.performDelete(character, deleteChats: true) }
                }
                Button("Delete character, keep chats", role: .destructive) {
                    Task { await coordinator.performDelete(character, deleteChats: false) }
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("This can't be undone.")
            }
            .alert("Done", isPresented: noticeBinding) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(coordinator.noticeMessage ?? "")
            }
            .alert("Something went wrong", isPresented: errorBinding) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(coordinator.errorMessage ?? "")
            }
            .sheet(item: $coordinator.shareItem, onDismiss: { coordinator.removeExportedFile() }) { item in
                ShareSheet(items: [item.url])
                    .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $coordinator.isShowingImport) {
                CharacterImportView()
            }
    }

    private var deleteTitle: String {
        if let name = coordinator.deleteTarget?.name { return "Delete \(name)?" }
        return "Delete character?"
    }

    private var renameBinding: Binding<Bool> {
        Binding(get: { coordinator.renameTarget != nil }, set: { if !$0 { coordinator.renameTarget = nil } })
    }

    private var deleteBinding: Binding<Bool> {
        Binding(get: { coordinator.deleteTarget != nil }, set: { if !$0 { coordinator.deleteTarget = nil } })
    }

    private var noticeBinding: Binding<Bool> {
        Binding(get: { coordinator.noticeMessage != nil }, set: { if !$0 { coordinator.noticeMessage = nil } })
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { coordinator.errorMessage != nil }, set: { if !$0 { coordinator.errorMessage = nil } })
    }
}
