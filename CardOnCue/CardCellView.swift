import SwiftUI

/// The same issuer pass face in the library’s grid and compact list.
struct CardCellView: View {
    enum Layout { case tile, row }

    @ObservedObject private var catalog = CardCueBrandCatalog.shared
    @Environment(\.self) private var environment
    let card: CardModel
    var layout: Layout = .tile
    var onArchive: () -> Void

    private var isCompactRow: Bool { layout == .row && !environment.dynamicTypeSize.isAccessibilitySize }
    private let cardShape = RoundedRectangle(cornerRadius: 16)

    var body: some View {
        let style = card.cueBrandStyle
        let palette = CardLibraryPalette(card.themeTint.resolve(in: environment), dark: environment.colorScheme == .dark)

        VStack(alignment: .leading, spacing: 0) {
            if isCompactRow {
                HStack(spacing: 12) {
                    issuerMark(size: 44, accent: palette.accent)
                    VStack(alignment: .leading, spacing: 3) {
                        title(using: style)
                        if let locationName, locationName != card.name {
                            Text(locationName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .layoutPriority(1)
                    Spacer(minLength: 8)
                    statusSymbols
                }
                .padding(12)
            } else {
                VStack(alignment: .leading, spacing: 11) {
                    HStack(alignment: .top) {
                        issuerMark(size: 52, accent: palette.accent)
                        Spacer(minLength: 8)
                        statusSymbols
                    }
                    title(using: style)
                }
                .padding(14)
            }

            HStack(alignment: .bottom, spacing: 8) {
                metadata(accent: palette.accent)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if hasConfiguredLocations {
                    Image(systemName: "mappin.circle.fill")
                        .foregroundStyle(palette.accent)
                        .accessibilityLabel(Text("Location"))
                        .accessibilityIdentifier("cards.locationPin")
                }
            }
            .font(.caption.weight(.medium))
            .padding(.horizontal, isCompactRow ? 12 : 14)
            .padding(.vertical, 9)
            .background(Color(palette.footer))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(palette.ink)
        .background(palette.gradient)
        .clipShape(cardShape)
        .overlay {
            cardShape.strokeBorder(palette.ink.opacity(0.12), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .contentShape(cardShape)
        .contextMenu {
            Button(role: .destructive, action: onArchive) {
                Label(
                    NSLocalizedString("archive", value: "Archive", comment: "Archive card action"),
                    systemImage: "archivebox"
                )
            }
        }
    }

    private func issuerMark(size: CGFloat, accent: Color) -> some View {
        CueCardMark(card: card, size: size, usesLightTile: true)
            .overlay {
                RoundedRectangle(cornerRadius: size * 0.23)
                    .strokeBorder(accent.opacity(0.32), lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }

    private func title(using style: CardCueBrandStyle?) -> some View {
        let textStyle: Font.TextStyle = isCompactRow ? .headline : .title3
        return Text(card.name)
            .font(style?.titleFont(textStyle) ?? .system(textStyle, weight: .semibold))
            .lineLimit(environment.dynamicTypeSize.isAccessibilitySize ? nil : 2)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var statusSymbols: some View {
        HStack(spacing: 7) {
            ForEach(Array(card.categories.prefix(3)), id: \.self) { category in
                Image(systemName: category.sfSymbol)
                    .font(.caption2.weight(.semibold))
                    .accessibilityLabel(Text(category.label))
            }
            if card.oneTime && card.usedAt != nil {
                Image(systemName: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .accessibilityLabel("Used")
            }
        }
    }

    private func metadata(accent: Color) -> some View {
        let layout = environment.dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Label {
                Text(subtitle.text)
                    .lineLimit(environment.dynamicTypeSize.isAccessibilitySize ? nil : 1)
            } icon: {
                Image(systemName: subtitle.symbol)
                    .foregroundStyle(accent)
                    .accessibilityHidden(true)
            }

            if let expiryInfo = card.expiryInfo {
                if !environment.dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 4) }
                Label(expiryInfo, systemImage: card.isExpired ? "exclamationmark.triangle.fill" : "calendar")
                    .fontWeight(.semibold)
            }
        }
    }

    private var subtitle: (text: String, symbol: String) {
        if let cardholder = card.cardholderName { return (cardholder, "person.fill") }
        if !isCompactRow, let locationName { return (locationName, "mappin") }
        return (card.barcodeType.displayName, card.cueIdentifyingSymbol)
    }

    private var locationName: String? {
        [card.metadata["reminderLocationName"], card.locationName]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
    }

    private var hasConfiguredLocations: Bool {
        card.hasConfiguredLocations
            || (AlbertHeijnDirectory.matchesCard(card) && !AlbertHeijnReminderStores.bundled.isEmpty)
    }
}

struct CardLibraryPalette {
    let surface: Color.Resolved
    let highlight: Color.Resolved
    let footer: Color.Resolved
    let accentInk: Color.Resolved
    let usesLightInk: Bool

    init(_ tint: Color.Resolved, dark: Bool) {
        usesLightInk = dark
        let surface = dark ? Color.Resolved(red: 0.10, green: 0.11, blue: 0.13)
                           : Color.Resolved(red: 0.99, green: 0.98, blue: 0.96)
        self.surface = surface
        highlight = Self.blend(surface, with: tint, amount: dark ? 0.15 : 0.27)
        footer = Self.blend(surface, with: tint, amount: dark ? 0.060 : 0.075)
        let ink = dark ? Color.Resolved(red: 1, green: 1, blue: 1)
                       : Color.Resolved(red: 0, green: 0, blue: 0)
        accentInk = Self.blend(ink, with: tint, amount: dark ? 0.52 : 0.26)
    }

    var ink: Color { usesLightInk ? .white : .black }
    var accent: Color { Color(accentInk) }

    var gradient: LinearGradient {
        LinearGradient(stops: [
            .init(color: Color(highlight), location: 0),
            .init(color: Color(surface), location: 0.78),
            .init(color: Color(surface), location: 1)
        ], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private static func blend(_ base: Color.Resolved, with tint: Color.Resolved, amount: Float) -> Color.Resolved {
        func channel(_ original: Float, _ accent: Float) -> Float {
            original + (min(1, max(0, accent)) - original) * amount
        }
        return Color.Resolved(colorSpace: .sRGBLinear,
                              red: channel(base.linearRed, tint.linearRed),
                              green: channel(base.linearGreen, tint.linearGreen),
                              blue: channel(base.linearBlue, tint.linearBlue))
    }
}

/// A merchant's published artwork, or the user's explicitly chosen card icon.
struct CueCardMark: View {
    let card: CardModel
    let size: CGFloat
    var usesLightTile = false

    var body: some View {
        if let icon = card.getIcon(), showsSavedIcon(icon) {
            CardIconDisplay(icon: icon, size: size)
                .frame(width: size, height: size)
                .background(usesLightTile ? Color.white : .clear, in: RoundedRectangle(cornerRadius: size * 0.23))
                .accessibilityHidden(true)
        } else {
            CardCueMerchantGlyph(source: .card(card), size: size, categorySymbol: card.categories.first?.sfSymbol)
        }
    }

    private func showsSavedIcon(_ icon: CardIcon) -> Bool {
        switch icon.type {
        case .automatic: return false
        case .libraryArtwork: return !icon.value.isEmpty
        case .sfSymbol:
            guard !icon.value.isEmpty else { return false }
            return icon.colorHex != nil || icon.backgroundColorHex != nil || card.metadata["cueIconSource"] == "user"
        case .text, .emoji: return !icon.value.isEmpty
        case .image, .drawing:
            let isSavedCustomIcon = (icon.value as NSString).lastPathComponent == "\(card.id)_icon.jpg"
            guard isSavedCustomIcon || card.metadata["cueIconSource"] == "user" else { return false }
            return CardImageStorageService.shared.loadIconImage(icon.value) != nil
        }
    }
}
