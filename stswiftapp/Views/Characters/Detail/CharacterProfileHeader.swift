import SwiftUI

/// Large avatar, name, creator line, favorite star and tags.
struct CharacterProfileHeader: View {
    let character: STCharacter
    let draft: STCharacterDraft
    let libraryTags: [STTag]
    let onToggleFavorite: () -> Void
    let onOpenAvatar: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Button(action: onOpenAvatar) {
                STAuthAsyncImage(avatar: character.avatar, name: character.name, cornerRadius: 20, size: 180)
                    .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("View avatar")

            HStack(spacing: 8) {
                Text(character.name)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                Button(action: onToggleFavorite) {
                    Image(systemName: character.fav ? "star.fill" : "star")
                        .font(.title3)
                        .foregroundStyle(character.fav ? .yellow : .secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(character.fav ? "Remove from favorites" : "Add to favorites")
            }

            if let byline = Self.byline(creator: draft.creator, version: draft.characterVersion) {
                Text(byline)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if !libraryTags.isEmpty {
                ProfileChipFlowLayout(spacing: 6) {
                    ForEach(libraryTags) { TagChip(tag: $0) }
                }
            }
            if !draft.tags.isEmpty {
                ProfileChipFlowLayout(spacing: 6) {
                    ForEach(draft.tags, id: \.self) { tag in
                        Text(tag)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .overlay(Capsule().strokeBorder(Color.secondary.opacity(0.35)))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    /// "by Creator · v1.2", or nil when both are empty.
    static func byline(creator: String, version: String) -> String? {
        var parts: [String] = []
        let creator = creator.trimmingCharacters(in: .whitespacesAndNewlines)
        let version = version.trimmingCharacters(in: .whitespacesAndNewlines)
        if !creator.isEmpty { parts.append("by \(creator)") }
        if !version.isEmpty { parts.append(version.lowercased().hasPrefix("v") ? version : "v\(version)") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// Wrapping, centered row layout for chips.
struct ProfileChipFlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.reduce(0) { $0 + $1.height } + CGFloat(max(rows.count - 1, 0)) * spacing
        let width = proposal.width ?? rows.map(\.width).max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX + (bounds.width - row.width) / 2
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let extra = rows[rows.count - 1].indices.isEmpty ? 0 : spacing
            if rows[rows.count - 1].width + extra + size.width > width, !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row())
            }
            let i = rows.count - 1
            rows[i].width += (rows[i].indices.isEmpty ? 0 : spacing) + size.width
            rows[i].height = max(rows[i].height, size.height)
            rows[i].indices.append(index)
        }
        return rows
    }
}

// MARK: - Full-screen avatar

/// Full-screen avatar with pinch-to-zoom, double-tap zoom and a close button.
struct CharacterAvatarViewer: View {
    let avatar: String
    let name: String
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var failed = false
    @State private var scale: CGFloat = 1
    @State private var baseScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var baseOffset: CGSize = .zero

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            Group {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .scaleEffect(scale)
                        .offset(offset)
                        .gesture(zoomGesture)
                        .simultaneousGesture(dragGesture)
                        .onTapGesture(count: 2) { withAnimation { resetOrZoom() } }
                } else if failed {
                    Label("Couldn't load the image", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.white.opacity(0.8))
                } else {
                    ProgressView().tint(.white)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .white.opacity(0.3))
                    .padding()
            }
            .accessibilityLabel("Close")
        }
        .task(id: avatar) { await load() }
    }

    private var zoomGesture: some Gesture {
        MagnifyGesture()
            .onChanged { scale = min(max(baseScale * $0.magnification, 1), 6) }
            .onEnded { _ in
                baseScale = scale
                if scale <= 1 { withAnimation { resetOrZoom(forceReset: true) } }
            }
    }

    private var dragGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                guard scale > 1 else { return }
                offset = CGSize(width: baseOffset.width + value.translation.width,
                                height: baseOffset.height + value.translation.height)
            }
            .onEnded { _ in baseOffset = offset }
    }

    private func resetOrZoom(forceReset: Bool = false) {
        if scale > 1 || forceReset {
            scale = 1; baseScale = 1; offset = .zero; baseOffset = .zero
        } else {
            scale = 2.5; baseScale = 2.5
        }
    }

    /// The full-size card image (not the thumbnail), falling back to the thumbnail.
    private func load() async {
        let file = avatar.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&=+"))) ?? avatar
        let paths = ["/characters/\(avatar.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? avatar)",
                     "/thumbnail?type=avatar&file=\(file)"]
        for path in paths {
            guard var request = STAPIClient.shared.authenticatedRequest(for: path) else { continue }
            request.timeoutInterval = 20
            if STAvatarRevisions.shared.revision(for: avatar) > 0 { request.cachePolicy = .reloadIgnoringLocalCacheData }
            if let (data, response) = try? await STAPIClient.shared.urlSessionForImages.data(for: request),
               (response as? HTTPURLResponse)?.statusCode == 200,
               let loaded = UIImage(data: data) {
                image = loaded
                return
            }
        }
        failed = true
    }
}
