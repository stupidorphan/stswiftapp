import SwiftUI
import PhotosUI

/// Avatar preview with a "Change photo" picker and the crop screen.
struct EditorAvatarSection: View {
    @Bindable var model: CharacterEditorModel
    @State private var pickerItem: PhotosPickerItem?
    @State private var pending: EditorPickedPhoto?
    @State private var isLoadingPhoto = false
    @State private var photoError: String?

    var body: some View {
        Section {
            VStack(spacing: 12) {
                preview
                HStack(spacing: 16) {
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        Label(hasAvatar ? "Change photo" : "Choose photo", systemImage: "photo")
                    }
                    .buttonStyle(.borderless)
                    if model.photo != nil {
                        Button("Remove", role: .destructive) { model.clearPhoto() }
                            .buttonStyle(.borderless)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task { await load(item) }
        }
        .sheet(item: $pending) { photo in
            NavigationStack {
                AvatarCropView(photo: photo, onCancel: { pending = nil }) { crop in
                    model.setPhoto(photo, crop: crop)
                    pending = nil
                }
            }
            .interactiveDismissDisabled()
        }
        .alert("Couldn't use that photo", isPresented: Binding(get: { photoError != nil }, set: { if !$0 { photoError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(photoError ?? "")
        }
    }

    private var hasAvatar: Bool { model.isEditing || model.photo != nil }

    @ViewBuilder
    private var preview: some View {
        ZStack {
            if let image = model.croppedPreview {
                Image(uiImage: image)
                    .resizable().scaledToFill()
                    .frame(width: 140, height: 140)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
            } else if model.isEditing, let avatar = model.currentAvatarName {
                STAuthAsyncImage(avatar: avatar, name: model.draft.name, cornerRadius: 16, size: 140)
            } else {
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color(.secondarySystemFill))
                    .frame(width: 140, height: 140)
                    .overlay {
                        Image(systemName: "person.crop.square")
                            .font(.system(size: 48))
                            .foregroundStyle(.secondary)
                    }
            }
            if isLoadingPhoto { ProgressView().padding(12).background(.regularMaterial, in: .circle) }
        }
    }

    private func load(_ item: PhotosPickerItem) async {
        isLoadingPhoto = true
        defer { isLoadingPhoto = false; pickerItem = nil }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                photoError = "The photo couldn't be read."
                return
            }
            let photo = await Task.detached(priority: .userInitiated) { EditorPickedPhoto.make(from: data) }.value
            if let photo { pending = photo } else { photoError = "That file isn't an image the app can open." }
        } catch {
            photoError = error.localizedDescription
        }
    }
}
