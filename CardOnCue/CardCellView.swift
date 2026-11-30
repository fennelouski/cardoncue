//
//  CardCellView.swift
//  CardOnCue
//
//  Card-style cell used by the masonry grid on the main list. Replaces the old
//  CardRowView. Shows the brand icon, name, one subtitle line, expiry, a subtle
//  per-card color theme, category symbols, and status badges.
//

import SwiftUI
import ImageIO

struct CardCellView: View {
    @ObservedObject private var catalog = CardCueBrandCatalog.shared
    let card: CardModel
    var roomy = false
    var locationHint: String? = nil
    var onArchive: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let brand = card.cueBrandStyle
        let stacks = dynamicTypeSize.isAccessibilitySize
        let layout = stacks
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 14))
        let titleStyle: Font.TextStyle = roomy ? .title2 : .headline

        layout {
            CueCardMark(card: card, size: roomy ? 56 : 48, onDarkCard: brand != nil)

            VStack(alignment: .leading, spacing: 4) {
                Text(card.name)
                    .font(brand?.titleFont(titleStyle) ?? .system(titleStyle, weight: .semibold))
                    .lineLimit(stacks || roomy ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)

                ForEach(Array([card.cardholderName, locationHint].compactMap { $0 }.enumerated()), id: \.offset) { _, label in
                    Text(label)
                        .font(.subheadline)
                        .foregroundStyle(brand == nil ? Color.secondary : Color.white.opacity(0.83))
                        .lineLimit(stacks || roomy ? nil : 1)
                }

                if let expiryInfo = card.expiryInfo {
                    Text(expiryInfo)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(brand == nil ? Color.primary : Color.white)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            trailingBadges
        }
        .foregroundStyle(brand == nil ? Color.primary : Color.white)
        .padding(roomy ? 20 : 16)
        .frame(minHeight: roomy ? 116 : 84)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if let brand {
                CuePassArtwork(brand: brand)
            } else {
                RoundedRectangle(cornerRadius: 16)
                    .fill(.background)
                    .overlay {
                        RoundedRectangle(cornerRadius: 16)
                            .strokeBorder(card.themeTint.opacity(0.40), lineWidth: 1)
                    }
            }
        }
        .contentShape(.rect(cornerRadius: 16))
        .contextMenu {
            Button(role: .destructive, action: onArchive) {
                Label(
                    NSLocalizedString("archive", value: "Archive", comment: "Archive card action"),
                    systemImage: "archivebox"
                )
            }
        }
    }

    /// Category symbols (up to 3) plus the expired/used status badge.
    private var trailingBadges: some View {
        HStack(spacing: 5) {
            ForEach(Array(card.categories.prefix(3)), id: \.self) { category in
                Image(systemName: category.sfSymbol)
                    .font(.system(size: 11))
                    .foregroundColor(category.tint)
            }

            if card.isExpired {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(.red)
                    .font(.system(size: 14))
            } else if card.oneTime && card.usedAt != nil {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.appGreen)
                    .font(.system(size: 14))
            }
        }
    }

}

/// The card face borrows from a printed pass, not an issuer's official artwork.
struct CuePassArtwork: View {
    let brand: CardCueBrandStyle
    var includesWatermark = true

    var body: some View {
        RoundedRectangle(cornerRadius: 16)
            .fill(brand.panelAccent)
            .overlay {
                LinearGradient(colors: [.black.opacity(0.20), .black.opacity(0.01)],
                               startPoint: .leading, endPoint: .trailing)
            }
            .overlay(alignment: .trailing) {
                if includesWatermark {
                    Image(systemName: brand.glyph)
                        .font(.system(size: 103, weight: .regular))
                        .rotationEffect(.degrees(-17))
                        .foregroundStyle(.white.opacity(0.085))
                        .offset(x: 13, y: 11)
                        .accessibilityHidden(true)
                }
            }
            .clipShape(.rect(cornerRadius: 16))
            .accessibilityHidden(true)
    }
}

/// A merchant tint and recognizable glyph when no usable saved asset is available.
/// A user's chosen symbol or locally accessible image takes priority.
struct CueCardMark: View {
    @ObservedObject private var catalog = CardCueBrandCatalog.shared
    let card: CardModel
    let size: CGFloat
    var onDarkCard = false

    var body: some View {
        if let icon = card.getIcon(), showsSavedIcon(icon) {
            CardIconDisplay(icon: icon, size: size)
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else {
            CardCueMerchantGlyph(card: card, size: size, onDarkCard: onDarkCard)
        }
    }

    private func showsSavedIcon(_ icon: CardIcon) -> Bool {
        switch icon.type {
        case .automatic: return false
        case .sfSymbol:
            if card.metadata["cueIconSource"] == "user" || card.cueBrandStyle == nil { return true }
            // Imported cards can still have a tinted generic credit-card icon.
            // Prefer the issuer's mark; never write over the saved icon.
            if ["creditcard", "creditcard.fill", "wallet.pass", "wallet.pass.fill"].contains(icon.value) {
                return false
            }
            return icon.colorHex != nil || icon.backgroundColorHex != nil
        case .text, .emoji: return !icon.value.isEmpty
        case .image, .drawing:
            let url = icon.value.hasPrefix("/") ? URL(fileURLWithPath: icon.value) : URL(string: icon.value)
            guard let url, url.isFileURL else { return false }
            return FileManager.default.fileExists(atPath: url.path)
        }
    }
}

// Display only: the user’s original title remains intact in details and search.
enum CueIssuerPassCopy {
    static func title(_ original: String, issuer: String, holder: String?) -> String {
        let issuerWords = issuer.split { !$0.isLetter && !$0.isNumber }
        guard !issuerWords.isEmpty else { return original }
        let parts = issuerWords.enumerated().map { offset, word in
            if offset == issuerWords.count - 1, word.count > 2, word.lowercased().hasSuffix("s") {
                return NSRegularExpression.escapedPattern(for: String(word.dropLast())) + "['’]?s"
            }
            return NSRegularExpression.escapedPattern(for: String(word))
        }
        let pattern = #"(?<![\p{L}\p{N}])"# + parts.joined(separator: #"[^\p{L}\p{N}]+"#) + #"(?![\p{L}\p{N}])"#
        guard let hit = original.range(of: pattern, options: [.regularExpression, .caseInsensitive]) else {
            return original
        }
        let trimmed = (original[..<hit.lowerBound] + original[hit.upperBound...])
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "–—-:")))
        if trimmed.isEmpty { return holder ?? String(localized: "Pass") }
        if let cut = trimmed.range(of: #"['’]s\s+(?:pass|card)$"#, options: [.regularExpression, .caseInsensitive]) {
            let first = String(trimmed[..<cut.lowerBound])
            if !first.isEmpty, holder?.split(separator: " ").first?.caseInsensitiveCompare(first) == .orderedSame {
                return first
            }
        }
        return trimmed
    }
}

struct CueIssuerPassRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicType
    let card: CardModel
    let brand: CardCueBrandStyle
    let locationHint: String?
    let roomy: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                let title = CueIssuerPassCopy.title(card.name, issuer: brand.displayName, holder: card.cardholderName)
                Text(title)
                    .font(brand.titleFont(roomy ? .title3 : .headline))
                    .lineLimit(roomy || dynamicType.isAccessibilitySize ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
                if let locationHint {
                    Text(locationHint).font(.caption).foregroundStyle(.white.opacity(0.83))
                }
                if let expiry = card.expiryInfo {
                    Text(expiry).font(.caption).foregroundStyle(.white.opacity(0.83))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if card.metadata["cueIconSource"] == "user" {
                CueCardMark(card: card, size: 26, onDarkCard: true)
            }
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.83))
                .accessibilityHidden(true)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, roomy ? 13 : 10)
        .frame(minHeight: roomy ? 54 : 44)
        .contentShape(.rect)
        .accessibilityIdentifier("wallet.pass")
    }
}

struct CueIssuerHeading: View {
    let brand: CardCueBrandStyle
    let title: String
    let count: Int
    let roomy: Bool
    @State private var logo: UIImage?
    @State private var loadedAsset: CardCueCatalogWire.ReviewedAsset?

    var body: some View {
        HStack(spacing: 12) {
            let size: CGFloat = roomy ? 45 : 36
            if let logo, loadedAsset == brand.reviewedAsset,
               let asset = loadedAsset, asset.path() != nil {
                Image(uiImage: logo)
                    .resizable()
                    .scaledToFit()
                    .padding(4)
                    .frame(width: size * 1.35, height: size)
                    .background(.white, in: .rect(cornerRadius: 8))
                    .accessibilityHidden(true)
            } else {
                Image(systemName: brand.glyph)
                    .font(.system(size: size * 0.45, weight: .semibold))
                    .frame(width: size, height: size)
                    .background(.white.opacity(0.15), in: .rect(cornerRadius: 8))
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(brand.titleFont(roomy ? .title3 : .headline))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let asset = loadedAsset, asset.path() != nil, let credit = asset.attribution, logo != nil {
                    Text(credit)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.83))
                }
            }
            Spacer(minLength: 4)
            Text(count, format: .number)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.white.opacity(0.83))
                .accessibilityLabel(Text("\(count) cards"))
        }
        .foregroundStyle(.white)
        .task(id: brand.reviewedAsset) {
            logo = nil
            loadedAsset = nil
            guard let asset = brand.reviewedAsset,
                  let bytes = await CardCueBrandCatalog.shared.reviewedArtwork(for: asset),
                  !Task.isCancelled,
                  let image = Self.thumbnail(bytes) else { return }
            loadedAsset = asset
            logo = image
        }
    }

    private static func thumbnail(_ data: Data) -> UIImage? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
              CGImageSourceGetCount(source) == 1 else { return nil }
        let sizes = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                     kCGImageSourceCreateThumbnailWithTransform: true,
                     kCGImageSourceThumbnailMaxPixelSize: 196] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, sizes) else { return nil }
        return UIImage(cgImage: image)
    }
}
