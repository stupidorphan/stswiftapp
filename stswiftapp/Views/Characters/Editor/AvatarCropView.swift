import SwiftUI

/// Pan and zoom a photo inside a square frame, then confirm the crop.
struct AvatarCropView: View {
    let photo: EditorPickedPhoto
    var onCancel: () -> Void
    var onDone: (STAvatarCrop) -> Void

    @State private var zoom: CGFloat = 1
    @State private var offset: CGSize = .zero
    @GestureState private var pinch: CGFloat = 1
    @GestureState private var drag: CGSize = .zero

    private let maxZoom: CGFloat = 6

    var body: some View {
        GeometryReader { proxy in
            let side = max(120, min(proxy.size.width - 32, proxy.size.height - 160))
            VStack(spacing: 20) {
                Spacer(minLength: 0)
                cropFrame(side: side)
                Text("Drag to move, pinch to zoom.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Use photo") {
                        onDone(AvatarCropMath.crop(imageSize: photo.pixelSize, frameSide: side,
                                                   zoom: zoom, offset: offset))
                    }
                }
            }
        }
        .navigationTitle("Crop photo")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func cropFrame(side: CGFloat) -> some View {
        let size = photo.pixelSize
        let liveZoom = min(max(zoom * pinch, 1), maxZoom)
        let scale = AvatarCropMath.baseScale(imageSize: size, frameSide: side) * liveZoom
        let liveOffset = AvatarCropMath.clampedOffset(
            CGSize(width: offset.width + drag.width, height: offset.height + drag.height),
            imageSize: size, frameSide: side, zoom: liveZoom)
        return Image(uiImage: photo.image)
            .resizable()
            .frame(width: size.width * scale, height: size.height * scale)
            .offset(liveOffset)
            .frame(width: side, height: side)
            .clipped()
            .overlay(Rectangle().strokeBorder(.white.opacity(0.8), lineWidth: 1))
            .overlay(Rectangle().strokeBorder(.black.opacity(0.3), lineWidth: 0.5).padding(1))
            .contentShape(Rectangle())
            .gesture(
                DragGesture()
                    .updating($drag) { value, state, _ in state = value.translation }
                    .onEnded { value in
                        offset = AvatarCropMath.clampedOffset(
                            CGSize(width: offset.width + value.translation.width,
                                   height: offset.height + value.translation.height),
                            imageSize: size, frameSide: side, zoom: zoom)
                    }
                    .simultaneously(with:
                        MagnifyGesture()
                            .updating($pinch) { value, state, _ in state = value.magnification }
                            .onEnded { value in
                                zoom = min(max(zoom * value.magnification, 1), maxZoom)
                                offset = AvatarCropMath.clampedOffset(offset, imageSize: size, frameSide: side, zoom: zoom)
                            }
                    )
            )
            .accessibilityLabel("Crop frame")
    }
}
