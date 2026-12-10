import SwiftUI

/// Checkmark circle shown on rows and cards in selection mode.
struct SelectionIndicator: View {
    let isSelected: Bool
    var body: some View {
        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
            .font(.title3)
            .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            .accessibilityHidden(true)
    }
}

/// One character in the list layout.
struct CharacterListRow: View {
    let character: STCharacter
    let tags: [STTag]
    var selection: Bool? = nil   // nil when not selecting

    var body: some View {
        HStack(spacing: 12) {
            if let selection { SelectionIndicator(isSelected: selection) }
            STAuthAsyncImage(avatar: character.avatar, name: character.name, cornerRadius: 10, size: 52)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(character.name).font(.headline).lineLimit(1)
                    if character.fav {
                        Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow)
                            .accessibilityLabel("Favorite")
                    }
                }
                if let subtitle = CharacterLibraryQuery.subtitle(for: character) {
                    Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                if !tags.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(tags.prefix(3)) { TagChip(tag: $0) }
                        if tags.count > 3 {
                            Text("+\(tags.count - 3)").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

/// One character in the grid layout.
struct CharacterGridCard: View {
    let character: STCharacter
    var selection: Bool? = nil

    var body: some View {
        VStack(spacing: 6) {
            STAuthAsyncImage(avatar: character.avatar, name: character.name, cornerRadius: 14, size: 112)
                .overlay(alignment: .topTrailing) {
                    if let selection {
                        SelectionIndicator(isSelected: selection)
                            .padding(4)
                            .background(.thinMaterial, in: Circle())
                            .padding(4)
                    }
                }
                .opacity(selection == false ? 0.75 : 1)
            HStack(spacing: 3) {
                Text(character.name).font(.subheadline).lineLimit(1)
                if character.fav {
                    Image(systemName: "star.fill").font(.caption2).foregroundStyle(.yellow)
                        .accessibilityLabel("Favorite")
                }
            }
            .frame(maxWidth: 112)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }
}

/// Horizontally scrolling filter chips: favorites, untagged, and one chip per library tag.
struct LibraryFilterBar: View {
    @Binding var filter: CharacterLibraryFilter
    let tags: [STTag]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if filter.isActive {
                    Button { withAnimation { filter.clear() } } label: {
                        Label("Clear", systemImage: "xmark.circle.fill")
                            .font(.subheadline)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Capsule().fill(Color.red.opacity(0.15)))
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear filters")
                }
                FilterPill(title: "Favorites", systemImage: "star.fill", state: filter.favoritesOnly ? .include : nil) {
                    filter.favoritesOnly.toggle()
                }
                FilterPill(title: "Untagged", systemImage: "tag.slash", state: filter.untaggedOnly ? .include : nil) {
                    filter.toggleUntagged()
                }
                ForEach(tags) { tag in
                    TagFilterChip(tag: tag, state: filter.state(of: tag.id)) { filter.cycle(tag: tag.id) }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 6)
        }
        .background(.bar)
    }
}

private struct FilterPill: View {
    let title: String
    let systemImage: String
    let state: TagFilterState?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.subheadline)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Capsule().fill(state == nil ? Color(.systemGray5) : Color.accentColor))
                .foregroundStyle(state == nil ? Color.primary : Color.white)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(state == nil ? [] : .isSelected)
    }
}

/// A library tag chip with include / exclude / off states.
private struct TagFilterChip: View {
    let tag: STTag
    let state: TagFilterState?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                switch state {
                case .include?: Image(systemName: "checkmark").font(.caption.bold())
                case .exclude?: Image(systemName: "nosign").font(.caption.bold())
                case nil: EmptyView()
                }
                Text(tag.name).font(.subheadline).strikethrough(state == .exclude)
            }
            .lineLimit(1)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Capsule().fill(Color(css: tag.color) ?? Color(.systemGray5)))
            .foregroundStyle(foreground)
            .opacity(state == nil ? 0.55 : 1)
            .overlay(Capsule().strokeBorder(borderColor, lineWidth: state == nil ? 0 : 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tag.name)
        .accessibilityValue(state == .include ? "Included" : state == .exclude ? "Excluded" : "Off")
    }

    private var borderColor: Color { state == .exclude ? .red : .accentColor }

    private var foreground: Color {
        if let text = Color(css: tag.color2) { return text }
        if let bg = CSSColor(css: tag.color), bg.alpha >= 0.5 { return bg.prefersDarkText ? .black : .white }
        return .primary
    }
}
