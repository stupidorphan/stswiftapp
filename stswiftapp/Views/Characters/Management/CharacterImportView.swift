import SwiftUI
import UniformTypeIdentifiers

/// Import characters from files or URLs. Owned by the Management work area.
struct CharacterImportView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("characterImportAddTags") private var addTags = false
    @State private var importer = CharacterImporter()
    @State private var showingFilePicker = false
    @State private var urlText = ""

    private var canImportURLs: Bool {
        !importer.isRunning && !urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                filesSection
                urlSection
                optionsSection
                if importer.hasResults { resultsSection }
            }
            .navigationTitle("Import characters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if !importer.hasResults {
                        Button("Cancel") { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .disabled(importer.isRunning)
                }
            }
            .fileImporter(
                isPresented: $showingFilePicker,
                allowedContentTypes: Self.allowedTypes,
                allowsMultipleSelection: true
            ) { result in
                guard case .success(let urls) = result, !urls.isEmpty else { return }
                Task { await importer.importFiles(urls, addTags: addTags) }
            }
            .interactiveDismissDisabled(importer.isRunning)
        }
    }

    // MARK: Sections

    private var filesSection: some View {
        Section {
            Button {
                showingFilePicker = true
            } label: {
                Label("Choose files…", systemImage: "doc.badge.plus")
            }
            .disabled(importer.isRunning)
        } header: {
            Text("From files")
        } footer: {
            Text("PNG, JSON, CHARX, YAML and BYAF character cards.")
        }
    }

    private var urlSection: some View {
        Section {
            TextField("One web address per line", text: $urlText, axis: .vertical)
                .lineLimit(3...8)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            HStack {
                PasteButton(payloadType: String.self) { strings in
                    guard let text = strings.first, !text.isEmpty else { return }
                    urlText = urlText.isEmpty ? text : urlText + "\n" + text
                }
                .labelStyle(.titleAndIcon)
                .buttonBorderShape(.capsule)
                Spacer()
                Button("Import") {
                    let text = urlText
                    urlText = ""
                    Task { await importer.importURLs(from: text, addTags: addTags) }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canImportURLs)
            }
        } header: {
            Text("From URL")
        } footer: {
            Text("Works with Chub, JanitorAI, Pygmalion, RisuRealm, AICharacterCards and Perchance.")
        }
    }

    private var optionsSection: some View {
        Section {
            Toggle("Add the card's tags to the library", isOn: $addTags)
        } footer: {
            Text("Tags stored in an imported card are added to the library and assigned to the new character.")
        }
    }

    private var resultsSection: some View {
        Section("Results") {
            ForEach(importer.items) { item in
                ImportResultRow(item: item)
            }
        }
    }

    // MARK: File types

    /// PNG and JSON plus the other formats SillyTavern accepts, looked up by extension.
    private static let allowedTypes: [UTType] = {
        var types: [UTType] = [.png, .json]
        for ext in ["charx", "yaml", "yml", "byaf"] {
            if let type = UTType(filenameExtension: ext), !types.contains(type) { types.append(type) }
        }
        return types
    }()
}

private struct ImportResultRow: View {
    let item: CharacterImportItem

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            icon
                .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 2) {
                switch item.status {
                case .success(let name, let note):
                    Text(name)
                    Text(item.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    if let note {
                        Text(note).font(.caption).foregroundStyle(.orange)
                    }
                case .failure(let reason):
                    Text(item.title).lineLimit(2)
                    Text(reason).font(.caption).foregroundStyle(.red)
                case .waiting, .running:
                    Text(item.title).lineLimit(2)
                    Text(item.status == .running ? "Importing…" : "Waiting")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var icon: some View {
        switch item.status {
        case .waiting:
            Image(systemName: "clock").foregroundStyle(.secondary)
        case .running:
            ProgressView()
        case .success:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .failure:
            Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
        }
    }
}
