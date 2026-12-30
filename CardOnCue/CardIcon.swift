import Foundation
import Combine
import CryptoKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Represents different types of icons that can be used for cards
enum CardIconType: String, Codable, Sendable {
    case automatic // Auto-assigned based on business name
    case sfSymbol // SF Symbol with optional color
    case image // Custom image (from scan, library, or camera)
    case libraryArtwork // Stable identifier for a published library logo
    case emoji // Emoji character
    case text // Text rendered as image
    case drawing // User-drawn icon
}

/// Complete icon data structure
struct CardIcon: Sendable {
    var type: CardIconType
    var value: String // SF Symbol name, emoji, text, or image file path
    var colorHex: String? // For SF Symbols - hex color code
    var backgroundColorHex: String? // For SF Symbols - background color
    
    /// Create automatic icon
    static func automatic() -> CardIcon {
        CardIcon(type: .automatic, value: "", colorHex: nil, backgroundColorHex: nil)
    }
    
    /// Create SF Symbol icon
    static func sfSymbol(_ name: String, color: Color? = nil, backgroundColor: Color? = nil) -> CardIcon {
        CardIcon(
            type: .sfSymbol,
            value: name,
            colorHex: color?.toHex(),
            backgroundColorHex: backgroundColor?.toHex()
        )
    }
    
    /// Create image icon
    nonisolated static func image(_ filePath: String) -> CardIcon {
        CardIcon(type: .image, value: filePath, colorHex: nil, backgroundColorHex: nil)
    }

    static func libraryArtwork(_ id: String) -> CardIcon {
        CardIcon(type: .libraryArtwork, value: id, colorHex: nil, backgroundColorHex: nil)
    }
    
    /// Create emoji icon
    static func emoji(_ emoji: String) -> CardIcon {
        CardIcon(type: .emoji, value: emoji, colorHex: nil, backgroundColorHex: nil)
    }
    
    /// Create text icon
    static func text(_ text: String) -> CardIcon {
        CardIcon(type: .text, value: text, colorHex: nil, backgroundColorHex: nil)
    }
    
    /// Create drawing icon
    static func drawing(_ filePath: String) -> CardIcon {
        CardIcon(type: .drawing, value: filePath, colorHex: nil, backgroundColorHex: nil)
    }
}

extension Color {
    /// Convert Color to hex string
    func toHex() -> String? {
        #if canImport(UIKit)
        let uiColor = UIColor(self)
        guard let components = uiColor.cgColor.components, components.count >= 3 else {
            return nil
        }
        let r = Int(components[0] * 255)
        let g = Int(components[1] * 255)
        let b = Int(components[2] * 255)
        let a = components.count >= 4 ? Int(components[3] * 255) : 255
        return String(format: "#%02X%02X%02X%02X", r, g, b, a)
        #else
        return nil
        #endif
    }
    
    /// Create Color from hex string
    static func fromHex(_ hex: String) -> Color? {
        var hexSanitized = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        hexSanitized = hexSanitized.replacingOccurrences(of: "#", with: "")
        
        var rgb: UInt64 = 0
        
        guard Scanner(string: hexSanitized).scanHexInt64(&rgb) else {
            return nil
        }
        
        let r, g, b, a: CGFloat
        if hexSanitized.count == 8 {
            r = CGFloat((rgb & 0xFF000000) >> 24) / 255
            g = CGFloat((rgb & 0x00FF0000) >> 16) / 255
            b = CGFloat((rgb & 0x0000FF00) >> 8) / 255
            a = CGFloat(rgb & 0x000000FF) / 255
        } else if hexSanitized.count == 6 {
            r = CGFloat((rgb & 0xFF0000) >> 16) / 255
            g = CGFloat((rgb & 0x00FF00) >> 8) / 255
            b = CGFloat(rgb & 0x0000FF) / 255
            a = 1.0
        } else {
            return nil
        }
        
        return Color(red: r, green: g, blue: b, opacity: a)
    }
}

// MARK: - Codable Conformance
extension CardIcon: Codable {
    enum CodingKeys: String, CodingKey {
        case type, value, colorHex, backgroundColorHex
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        type = try container.decode(CardIconType.self, forKey: .type)
        value = try container.decode(String.self, forKey: .value)
        colorHex = try container.decodeIfPresent(String.self, forKey: .colorHex)
        backgroundColorHex = try container.decodeIfPresent(String.self, forKey: .backgroundColorHex)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(type, forKey: .type)
        try container.encode(value, forKey: .value)
        try container.encodeIfPresent(colorHex, forKey: .colorHex)
        try container.encodeIfPresent(backgroundColorHex, forKey: .backgroundColorHex)
    }
}


// Public merchant styling from the reviewed catalog, independent of private card data.
struct CardCueBrandStyle: Equatable, Sendable {
    let merchantID: String
    let displayName: String
    let glyph: String?
    let accentRGB: UInt32?
    let typeDesign: TypeDesign
    var asset: CardCueCatalogWire.Asset? = nil

    enum TypeDesign: Equatable, Sendable { case standard, rounded, serif, monospaced }

    var accent: Color {
        guard let accentRGB else { return .secondary }
        return Color(red: Double((accentRGB >> 16) & 255) / 255,
                     green: Double((accentRGB >> 8) & 255) / 255,
                     blue: Double(accentRGB & 255) / 255)
    }

    func titleFont(_ textStyle: Font.TextStyle) -> Font {
        let design: Font.Design
        switch typeDesign {
        case .standard: design = .default
        case .rounded: design = .rounded
        case .serif: design = .serif
        case .monospaced: design = .monospaced
        }
        return .system(textStyle, design: design, weight: .semibold)
    }


}

extension CardModel {
    @MainActor var cueBrandStyle: CardCueBrandStyle? {
        let catalog = CardCueBrandCatalog.shared
        for label in cueBrandLabels {
            if let style = catalog.style(label) { return style }
        }
        return catalog.style(website: metadata["websiteUrl"])
    }

    fileprivate var cueBrandLabels: [String] {
        [metadata["brandName"], name, metadata["cueIssuerName"], metadata["networkId"]].compactMap { $0 } + networkIds
    }

    var cueIdentifyingSymbol: String {
        switch barcodeType {
        case .qr: return "qrcode"
        case .code128, .ean13, .upcA: return "barcode"
        case .pdf417: return "doc.text"
        case .aztec: return "square.grid.2x2"
        case .code39, .itf: return "barcode.viewfinder"
        }
    }
}

struct CardCueMerchantGlyph: View {
    enum Source {
        case card(CardModel)
        case merchant(String)

        @MainActor func asset(in catalog: CardCueBrandCatalog) -> CardCueCatalogWire.Asset? {
            switch self {
            case .card(let card):
                for label in card.cueBrandLabels {
                    if let asset = catalog.style(label)?.asset, asset.expiresAt > .now { return asset }
                }
                if let asset = catalog.style(website: card.metadata["websiteUrl"])?.asset, asset.expiresAt > .now {
                    return asset
                }
                return catalog.libraryArtworkChoices(for: card).first?.asset
            case .merchant(let name):
                return catalog.style(name)?.asset
            }
        }
    }

    @ObservedObject private var catalog = CardCueBrandCatalog.shared
    let source: Source
    let size: CGFloat
    var categorySymbol: String? = nil

    var body: some View {
        CardCueArtworkImage(asset: source.asset(in: catalog), size: size, fallbackSymbol: fallbackSymbol,
                            fallbackArtwork: fallbackArtwork)
    }

    private var fallbackArtwork: CGImage? {
        #if os(iOS)
        guard case .card(let card) = source else { return nil }
        return AttractionPlaceholder.image(for: card)
        #else
        return nil
        #endif
    }

    private var fallbackSymbol: String? {
        guard case .card(let card) = source else { return nil }
        return card.cueBrandStyle?.glyph ?? categorySymbol ?? card.cueIdentifyingSymbol
    }
}

struct CardCueArtworkImage: View {
    let asset: CardCueCatalogWire.Asset?
    let size: CGFloat
    var fallbackSymbol: String? = nil
    var fallbackArtwork: CGImage? = nil
    var onAvailabilityChanged: ((Bool?) -> Void)? = nil
    @State private var loadedLogo: (asset: CardCueCatalogWire.Asset, image: CGImage)?

    var body: some View {
        let logo = loadedLogo.flatMap { loaded in
            loaded.asset == asset && loaded.asset.expiresAt > .now ? loaded.image : nil
        }
        Color.clear
            .overlay {
                if let logo {
                    Image(decorative: logo, scale: 1)
                        .resizable()
                        .scaledToFit()
                        .padding(size * 0.11)
                        .frame(width: size, height: size)
                        .background(.white, in: RoundedRectangle(cornerRadius: size * 0.23))
                } else if let fallbackArtwork {
                    Image(decorative: fallbackArtwork, scale: 1)
                        .resizable()
                        .scaledToFit()
                        .frame(width: size, height: size)
                        .clipShape(.rect(cornerRadius: size * 0.23))
                } else if let fallbackSymbol {
                    Image(systemName: fallbackSymbol)
                        .font(.system(size: size * 0.45, weight: .medium))
                }
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
            .task(id: asset) { await loadArtwork() }
    }

    private func loadArtwork() async {
        loadedLogo = nil
        onAvailabilityChanged?(nil)
        guard let asset, asset.expiresAt > .now else {
            onAvailabilityChanged?(false)
            return
        }

        let store = CardCueCatalogAssets.shared
        let cached = await store.cachedArtwork(for: asset)
        guard !Task.isCancelled else { return }
        if let cached, asset.expiresAt > .now {
            loadedLogo = (asset, cached.image)
            onAvailabilityChanged?(true)
        }

        if cached?.isThumbnail != false {
            let image = await store.image(for: asset)
            guard !Task.isCancelled else { return }
            if let image, asset.expiresAt > .now {
                loadedLogo = (asset, image)
                if cached == nil { onAvailabilityChanged?(true) }
            }
        }

        if loadedLogo != nil, asset.expiresAt > .now {
            try? await Task.sleep(for: .seconds(asset.expiresAt.timeIntervalSinceNow))
        }
        if !Task.isCancelled {
            loadedLogo = nil
            onAvailabilityChanged?(false)
        }
    }
}

/// The wire format contains public merchant data and content-addressed assets.
enum CardCueCatalogWire {
    static let manifestPath = "/api/catalog/v1/manifest.json"
    static let maxSnapshotBytes = 2 * 1024 * 1024
    static let maxAssetBytes = 512 * 1024
    static let maxBrands = 4_000
    static let origin = URL(string: "https://cardoncue.nathanfennel.com")!
    static let artworkOrigin = URL(string: "https://stockmedia.nathanfennel.com/media/cardoncue-catalog")!
    static let usDirectoryPath = "/api/issuer-directory/v1/US/"
    static let libraryArtworkPath = "/api/catalog/v1/library-artwork/US/CO/"

    struct USManifest: Codable, Sendable {
        struct IndexReference: Codable, Sendable {
            let path: String
            let sha256: String
            let bytes: Int
        }
        let schemaVersion: Int
        let market: String
        let revision: String
        let sourceDate: String
        let baseUrl: String
        let index: IndexReference

        var isValid: Bool { validates(directory: usDirectoryPath, indexPath: "issuers.json") }

        func validates(directory: String, indexPath: String) -> Bool {
            schemaVersion == 1 && market == "US" && utcDate(sourceDate) != nil
                && revision.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil
                && index.sha256 == revision && index.path == indexPath
                && (1...maxSnapshotBytes).contains(index.bytes)
                && baseUrl == artworkOrigin.absoluteString + directory + "releases/\(revision)/"
        }
    }

    struct ArtworkChoice: Identifiable, Sendable {
        let id: String
        let label: String
        let asset: Asset
    }

    struct LibraryArtworkIndex: Sendable {
        let choices: [String: [ArtworkChoice]]
        let names: [String: String]
        let hosts: [String: String]

        func options(labels: [String], website: String?) -> [ArtworkChoice] {
            let byName = Set(labels.flatMap(lookupKeys).compactMap { names[$0] })
            let byHost = website.flatMap(host(from:)).flatMap { hosts[$0] }
            let ids = byHost.map { byName.union([$0]) } ?? byName
            guard ids.count == 1, let id = ids.first else { return [] }
            return choices[id, default: []].filter { $0.asset.expiresAt > .now }
        }

        func asset(_ id: String) -> Asset? {
            guard let system = id.split(separator: "/").first else { return nil }
            return choices[String(system)]?.first { $0.id == id && $0.asset.expiresAt > .now }?.asset
        }
    }

    private struct LibraryArtworkPayload: Decodable {
        struct System: Decodable {
            struct Variant: Decodable {
                let id: String
                let label: String
                let image: USDirectory.Issuer.Logo
            }
            let id: String
            let names: [String]
            let hosts: [String]
            let options: [Variant]
        }
        let schemaVersion: Int
        let market: String
        let state: String
        let systems: [System]
        let additionalIssuers: [System]?
    }

    static func readLibraryArtwork(_ manifest: USManifest, bytes: Data) -> LibraryArtworkIndex? {
        guard manifest.validates(directory: libraryArtworkPath, indexPath: "artwork.json"),
              bytes.count == manifest.index.bytes, digest(bytes) == manifest.revision,
              let payload = try? JSONDecoder().decode(LibraryArtworkPayload.self, from: bytes),
              payload.schemaVersion == 1, payload.market == "US", payload.state == "CO",
              (1...250).contains(payload.systems.count) else { return nil }

        // The original systems array remains readable by clients that require two logos.
        let additionalIssuers = payload.additionalIssuers ?? []
        guard additionalIssuers.count <= 1_000,
              payload.systems.allSatisfy({
                  $0.id.range(of: #"^CO[0-9]{4}$"#, options: .regularExpression) != nil
                      && (2...3).contains($0.options.count)
              }) else { return nil }

        var choices: [String: [ArtworkChoice]] = [:]
        var names: [String: String] = [:]
        var hosts: [String: String] = [:]
        for system in payload.systems + additionalIssuers {
            guard system.id.range(of: #"^(CO[0-9]{4}|co-[a-z0-9]+(-[a-z0-9]+)*)$"#, options: .regularExpression) != nil,
                  system.id.count <= 100,
                  choices[system.id] == nil, (1...100).contains(system.names.count),
                  system.hosts.count <= 12, (1...3).contains(system.options.count) else { return nil }
            var identifiers = Set<String>()
            var logos = Set<URL>()
            var variants: [ArtworkChoice] = []
            for option in system.options {
                guard option.id.range(of: #"^[a-z][a-z0-9-]{0,31}$"#, options: .regularExpression) != nil,
                      identifiers.insert(option.id).inserted, (1...50).contains(option.label.count),
                      let asset = option.image.asset(in: manifest), logos.insert(asset.url).inserted else { return nil }
                variants.append(.init(id: "\(system.id)/\(option.id)", label: option.label, asset: asset))
            }
            choices[system.id] = variants
            for name in system.names {
                let key = normalized(name)
                guard (1...140).contains(key.count), names[key] == nil else { return nil }
                names[key] = system.id
            }
            for host in system.hosts {
                guard self.host(from: host) == host, hosts[host] == nil else { return nil }
                hosts[host] = system.id
            }
        }
        return LibraryArtworkIndex(choices: choices, names: names, hosts: hosts)
    }

    private struct USDirectory: Decodable {
        struct Issuer: Decodable {
            struct Logo: Decodable {
                let path: String
                let sha256: String
                let kind: String
                let checkedOn: String?
                let expiresOn: String?

                func asset(in manifest: USManifest) -> Asset? {
                    guard kind == "official-issuer-logo", let checkedOn, let expiresOn, utcDate(checkedOn) != nil,
                          checkedOn <= manifest.sourceDate, manifest.sourceDate < expiresOn,
                          let expiration = utcDate(expiresOn),
                          sha256.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil,
                          path == "images/\(sha256).png",
                          let url = URL(string: manifest.baseUrl + path) else { return nil }
                    return Asset(url: url, expiresAt: expiration)
                }
            }
            struct Program: Decodable { let name: String }
            let id: String
            let name: String
            let website: String?
            let program: Program?
            let image: Logo?
        }
        let schemaVersion: Int
        let market: String
        let issuers: [Issuer]
    }

    struct Manifest: Codable, Sendable {
        let schemaVersion: Int
        let revision: Int
        let market: String
        let profile: String
        let reviewedOn: String
        let artifactPath: String
        let size: Int
        let sha256: String
        let etag: String

        var isValid: Bool {
            let hex = CharacterSet(charactersIn: "abcdef0123456789")
            return schemaVersion == 1 && revision > 0 && market == "NL" && profile == "cardoncue"
                && (1...CardCueCatalogWire.maxSnapshotBytes).contains(size)
                && sha256.utf8.count == 64 && sha256.unicodeScalars.allSatisfy(hex.contains)
                && artifactPath == "/api/catalog/v1/snapshots/cardoncue/NL/\(sha256).json"
                && etag == "\"\(sha256)\""
        }
    }

    struct Payload: Decodable {
        let schemaVersion: Int
        let market: String
        let profile: String
        let brands: [Brand]
        let appearanceProfiles: [Brand]?
    }

    struct Alias: Decodable {
        let label: String
        let market: String?
    }

    struct Brand: Decodable {
        let id: String
        let displayName: String
        let aliases: [Alias]
        let appearance: Appearance?
        let domain: String?
        let domains: [String]?
        let asset: PublishedAsset?
    }

    struct Appearance: Decodable {
        struct Accent: Decodable { let background: String; let foreground: String }
        let accent: Accent?
        let glyphRole: String?
        let typographyToken: String?
    }

    struct PublishedAsset: Decodable {
        let url: URL
        let checkedOn: String
        let expiresOn: String
        let attribution: String?

        func validated(reviewedOn: String) -> Asset? {
            let value = url.absoluteString
            let prefixes = [CardCueCatalogWire.origin, CardCueCatalogWire.artworkOrigin].map {
                $0.absoluteString + "/api/catalog/v1/assets/"
            }
            guard attribution == nil, let prefix = prefixes.first(where: { value.hasPrefix($0) }),
                  value.dropFirst(prefix.count).range(
                    of: #"^[a-f0-9]{64}\.(png|jpg|webp)$"#, options: .regularExpression
                  ) != nil,
                  checkedOn <= reviewedOn, reviewedOn < expiresOn,
                  CardCueCatalogWire.utcDate(checkedOn) != nil,
                  let expiration = CardCueCatalogWire.utcDate(expiresOn) else { return nil }
            return Asset(url: url, expiresAt: expiration)
        }
    }

    struct Asset: Hashable, Sendable {
        let url: URL
        let expiresAt: Date

        var digest: String { url.deletingPathExtension().lastPathComponent }

        func decodeImage(_ bytes: Data) -> CGImage? {
            guard bytes.count <= CardCueCatalogWire.maxAssetBytes else { return nil }
            return CardCueCatalogWire.decodeImage(bytes, matching: digest, maxPixelSize: 256)
        }
    }

    static func decodeImage(_ bytes: Data, matching digest: String, maxPixelSize: Int) -> CGImage? {
        guard Self.digest(bytes) == digest,
              let source = CGImageSourceCreateWithData(bytes as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary)
    }

    struct Index: Sendable {
        let scoped: [String: CardCueBrandStyle]
        let global: [String: CardCueBrandStyle]
        let profiles: [String: CardCueBrandStyle]
        let domains: [String: CardCueBrandStyle]

        func style(_ name: String) -> CardCueBrandStyle? {
            canonicalStyle(name) ?? CardCueCatalogWire.lookupKeys(name).lazy.compactMap { profiles[$0] }.first
        }

        func canonicalStyle(_ name: String) -> CardCueBrandStyle? {
            CardCueCatalogWire.lookupKeys(name).lazy.compactMap { scoped[$0] ?? global[$0] }.first
        }
    }

    private static func makeStyle(id: String, displayName: String, appearance: Appearance?, asset: Asset?) -> CardCueBrandStyle {
        let glyph: String?
        switch appearance?.glyphRole {
        case "shopping-bag": glyph = "bag.fill"
        case "gift": glyph = "gift.fill"
        case "book": glyph = "book.closed.fill"
        case "coffee": glyph = "cup.and.saucer.fill"
        case "ticket": glyph = "ticket.fill"
        case "game-controller": glyph = "gamecontroller.fill"
        case "fitness": glyph = "figure.run"
        case "membership": glyph = "person.crop.rectangle.fill"
        case "grocery-cart": glyph = "cart.fill"
        case "grocery-basket": glyph = "basket.fill"
        default: glyph = nil
        }
        let type: CardCueBrandStyle.TypeDesign
        switch appearance?.typographyToken {
        case "system-rounded": type = .rounded
        case "system-serif": type = .serif
        case "system-monospace": type = .monospaced
        default: type = .standard
        }
        let accent = appearance?.accent.flatMap { UInt32($0.background.dropFirst(), radix: 16) }
        return .init(merchantID: id, displayName: displayName, glyph: glyph, accentRGB: accent, typeDesign: type, asset: asset)
    }

    static func read(_ manifest: Manifest, bytes: Data) -> Index? {
        guard manifest.isValid, bytes.count == manifest.size else { return nil }
        guard digest(bytes) == manifest.sha256,
              let decoded = try? JSONDecoder().decode(Payload.self, from: bytes),
              decoded.schemaVersion == manifest.schemaVersion,
              decoded.market == manifest.market, decoded.profile == manifest.profile,
              decoded.brands.count <= maxBrands,
              (decoded.appearanceProfiles?.count ?? 0) <= 500 else { return nil }
        var ids: Set<String> = []
        var scoped: [String: CardCueBrandStyle] = [:]
        var global: [String: CardCueBrandStyle] = [:]
        var profiles: [String: CardCueBrandStyle] = [:]
        var scopedProfiles: [String: CardCueBrandStyle] = [:]
        var domainOwners: [String: CardCueBrandStyle] = [:]
        var ambiguousDomains: Set<String> = []
        var profileDomainOwners: [String: CardCueBrandStyle] = [:]

        for (row, isProfile) in decoded.brands.map({ ($0, false) })
            + (decoded.appearanceProfiles ?? []).map({ ($0, true) }) {
            let validID = isProfile
                ? row.id.range(of: #"^[a-z0-9]+(?:-[a-z0-9]+)*$"#, options: .regularExpression) != nil && row.id.count <= 100
                : UUID(uuidString: row.id) != nil
            guard validID, ids.insert(row.id.lowercased()).inserted,
                  !row.displayName.isEmpty, row.displayName.count <= 100, row.aliases.count <= 100 else { return nil }
            if let accent = row.appearance?.accent {
                let valid = { (value: String) in value.count == 7 && value.first == "#"
                    && UInt32(value.dropFirst(), radix: 16) != nil }
                guard valid(accent.background), valid(accent.foreground) else { return nil }
            }
            let asset = row.asset?.validated(reviewedOn: manifest.reviewedOn)
            let style = makeStyle(id: row.id, displayName: row.displayName, appearance: row.appearance, asset: asset)
            for alias in row.aliases {
                let key = normalized(alias.label)
                guard !key.isEmpty, key.count <= 100 else { return nil }
                switch (isProfile, alias.market) {
                case (true, manifest.market):
                    guard add(style, key: key, to: &scopedProfiles) else { return nil }
                case (true, nil):
                    guard add(style, key: key, to: &profiles) else { return nil }
                case (false, manifest.market):
                    guard add(style, key: key, to: &scoped) else { return nil }
                case (false, nil):
                    guard add(style, key: key, to: &global) else { return nil }
                default: return nil
                }
            }
            if !isProfile, let domain = row.domain, let host = host(from: domain),
               !add(style, key: host, to: &domainOwners) {
                ambiguousDomains.insert(host)
            }
            if let domains = row.domains {
                guard isProfile, domains.count <= 16 else { return nil }
                for domain in domains {
                    guard host(from: domain) == domain,
                          add(style, key: domain, to: &profileDomainOwners) else { return nil }
                }
            }
        }
        domainOwners = profileDomainOwners.merging(domainOwners) { _, canonical in canonical }
        for domain in ambiguousDomains { domainOwners.removeValue(forKey: domain) }
        return Index(scoped: scoped, global: global, profiles: profiles.merging(scopedProfiles) { _, scoped in scoped },
                     domains: domainOwners)
    }

    static func read(_ manifest: USManifest, bytes: Data) -> Index? {
        guard manifest.isValid, bytes.count == manifest.index.bytes, digest(bytes) == manifest.revision,
              let directory = try? JSONDecoder().decode(USDirectory.self, from: bytes),
              directory.schemaVersion == manifest.schemaVersion, directory.market == manifest.market,
              directory.issuers.count <= maxBrands else { return nil }
        var ids: Set<String> = []
        var labels: [String: CardCueBrandStyle] = [:]
        var domains: [String: CardCueBrandStyle] = [:]
        var ambiguousLabels: Set<String> = []
        var ambiguousDomains: Set<String> = []
        for issuer in directory.issuers {
            guard issuer.id.range(of: #"^US-[0-9]{4}$"#, options: .regularExpression) != nil,
                  ids.insert(issuer.id).inserted, !issuer.name.isEmpty else { return nil }
            let style = makeStyle(id: issuer.id, displayName: issuer.name,
                                  appearance: nil, asset: issuer.image?.asset(in: manifest))
            for label in [issuer.name, issuer.program?.name].compactMap({ $0 }) {
                let key = normalized(label)
                if !key.isEmpty, !add(style, key: key, to: &labels) { ambiguousLabels.insert(key) }
            }
            if let site = issuer.website, let domain = host(from: site),
               !add(style, key: domain, to: &domains) { ambiguousDomains.insert(domain) }
        }
        for label in ambiguousLabels { labels.removeValue(forKey: label) }
        for domain in ambiguousDomains { domains.removeValue(forKey: domain) }
        return Index(scoped: labels, global: [:], profiles: [:], domains: domains.filter { $0.value.asset != nil })
    }

    private static func add(_ style: CardCueBrandStyle, key: String, to index: inout [String: CardCueBrandStyle]) -> Bool {
        guard index[key]?.merchantID == nil || index[key]?.merchantID == style.merchantID else { return false }
        index[key] = style
        return true
    }

    static func normalized(_ value: String) -> String {
        value.precomposedStringWithCompatibilityMapping.lowercased(with: Locale(identifier: "en_US_POSIX"))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func lookupKeys(_ value: String) -> [String] {
        let label = normalized(value)
        let issuer = label.replacingOccurrences(
            of: #"^[\p{L}][\p{L} .-]{0,45}?['’]s +"#, with: "", options: .regularExpression
        )
        let keys = label == issuer ? [label] : [label, issuer]
        let unparenthesized = keys.map { normalized($0.replacingOccurrences(of: "[()]", with: " ", options: .regularExpression)) }
        let candidates = keys + unparenthesized.filter { !keys.contains($0) }
        return candidates + candidates.compactMap { key in
            let stripped = key.replacingOccurrences(
                of: #" (?:loyalty card|membership card|rewards? card|gift card|card|membership|rewards|cadeaukaart|klantenkaart|klantenpas)$"#,
                with: "", options: .regularExpression
            )
            return stripped == key ? nil : stripped
        }
    }

    static func host(from website: String) -> String? {
        let input = website.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = URL(string: input.contains("://") ? input : "https://" + input)
        guard let url, url.scheme == "https" || url.scheme == "http",
              url.user == nil, url.password == nil, let host = url.host?.lowercased() else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    private static func utcDate(_ day: String) -> Date? {
        let format = Date.ISO8601FormatStyle().year().month().day().dateSeparator(.dash)
        guard let date = try? format.parse(day), format.format(date) == day else { return nil }
        return date
    }

    static func digest(_ bytes: Data) -> String {
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }
}

private final class CueCatalogNoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? { nil }
}

private actor CardCueCatalogTransport {
    static let shared = CardCueCatalogTransport()

    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 10
        session = URLSession(configuration: config, delegate: CueCatalogNoRedirects(), delegateQueue: nil)
    }

    func fetch(_ url: URL, limit: Int, isJSON: Bool) async throws -> Data {
        let value = url.absoluteString
        let catalogPath = [CardCueCatalogWire.origin, CardCueCatalogWire.artworkOrigin]
            .contains { value.hasPrefix($0.absoluteString + "/api/catalog/v1/") }
        let issuerPath = CardCueCatalogWire.artworkOrigin.absoluteString + CardCueCatalogWire.usDirectoryPath
        guard url.query == nil, url.fragment == nil,
              catalogPath || value.hasPrefix(issuerPath) else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        if isJSON {
            request.setValue("application/json", forHTTPHeaderField: "Accept")
        }
        let (stream, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.url == url,
              http.expectedContentLength <= Int64(limit) else { throw URLError(.badServerResponse) }
        var data = Data()
        if http.expectedContentLength > 0 { data.reserveCapacity(Int(http.expectedContentLength)) }
        for try await byte in stream {
            guard data.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return data
    }
}

private enum CardCueCatalogCache {
    static let directory = URL.cachesDirectory.appendingPathComponent("CardCueCatalog/v1", isDirectory: true)

    static func read(_ url: URL, limit: Int) -> Data? {
        guard let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        guard let bytes = try? file.read(upToCount: limit + 1), bytes.count <= limit else { return nil }
        return bytes
    }

    static func write(_ bytes: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: url, options: .atomic)
    }

    static func markUsed(_ url: URL, at date: Date = .now) {
        try? FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }
}

actor CardCueCatalogAssets {
    static let shared = CardCueCatalogAssets(
        directory: CardCueCatalogCache.directory.appendingPathComponent("artwork", isDirectory: true)
    ) { url in
        try await CardCueCatalogTransport.shared.fetch(url, limit: CardCueCatalogWire.maxAssetBytes, isJSON: false)
    }

    struct CachedArtwork: Sendable {
        let image: CGImage
        let isThumbnail: Bool
    }

    private struct Thumbnail: Codable {
        let sourceDigest: String
        let digest: String
        let bytes: Data
    }

    private var pending: [URL: Task<CGImage?, Never>] = [:]
    private let decoded = NSCache<NSString, CGImage>()
    private let directory: URL
    private let thumbnails: URL
    private let diskBudget: Int
    private let thumbnailBudget: Int
    private let fetch: @Sendable (URL) async throws -> Data
    private var checkedDiskBudget = false
    private static let thumbnailPixelSize = 64
    private static let maxThumbnailBytes = 32 * 1024

    init(directory: URL, diskBudget: Int = 256 * 1024 * 1024, fetch: @escaping @Sendable (URL) async throws -> Data) {
        self.directory = directory
        thumbnails = directory.appendingPathComponent("thumbnails", isDirectory: true)
        self.diskBudget = diskBudget
        thumbnailBudget = min(diskBudget / 8, 8 * 1024 * 1024)
        self.fetch = fetch
        decoded.totalCostLimit = 12 * 1024 * 1024
    }

    func cachedArtwork(for asset: CardCueCatalogWire.Asset) -> CachedArtwork? {
        guard asset.expiresAt > .now else { return nil }
        checkDiskBudget()
        if let image = cachedOriginal(for: asset) { return CachedArtwork(image: image, isThumbnail: false) }

        let file = thumbnails.appendingPathComponent(asset.digest)
        guard let data = CardCueCatalogCache.read(file, limit: Self.maxThumbnailBytes),
              let thumbnail = try? JSONDecoder().decode(Thumbnail.self, from: data),
              thumbnail.sourceDigest == asset.digest,
              let image = CardCueCatalogWire.decodeImage(
                  thumbnail.bytes, matching: thumbnail.digest, maxPixelSize: Self.thumbnailPixelSize
              ) else { return nil }
        CardCueCatalogCache.markUsed(file)
        return CachedArtwork(image: image, isThumbnail: true)
    }

    func image(for asset: CardCueCatalogWire.Asset) async -> CGImage? {
        guard asset.expiresAt > .now else { return nil }
        checkDiskBudget()
        if let image = cachedOriginal(for: asset) { return image }
        if let task = pending[asset.url] {
            let image = await task.value
            return asset.expiresAt > .now ? image : nil
        }
        let task = Task { () -> CGImage? in
            guard let bytes = try? await fetch(asset.url), let image = asset.decodeImage(bytes) else { return nil }
            let file = directory.appendingPathComponent(asset.digest)
            if (try? CardCueCatalogCache.write(bytes, to: file)) != nil {
                try? FileManager.default.removeItem(at: thumbnails.appendingPathComponent(asset.digest))
                trimDiskCache()
            }
            remember(image, for: asset)
            return image
        }
        pending[asset.url] = task
        let image = await task.value
        pending[asset.url] = nil
        return asset.expiresAt > .now ? image : nil
    }

    private func cachedOriginal(for asset: CardCueCatalogWire.Asset) -> CGImage? {
        if let image = decoded.object(forKey: asset.digest as NSString) { return image }
        let file = directory.appendingPathComponent(asset.digest)
        guard let bytes = CardCueCatalogCache.read(file, limit: CardCueCatalogWire.maxAssetBytes),
              let image = asset.decodeImage(bytes) else { return nil }
        CardCueCatalogCache.markUsed(file)
        remember(image, for: asset)
        return image
    }

    private func remember(_ image: CGImage, for asset: CardCueCatalogWire.Asset) {
        decoded.setObject(image, forKey: asset.digest as NSString, cost: image.bytesPerRow * image.height)
    }

    private func checkDiskBudget() {
        guard !checkedDiskBudget else { return }
        checkedDiskBudget = true
        trimDiskCache()
    }

    private func trimDiskCache() {
        trimFiles(in: directory, to: diskBudget - thumbnailBudget) { file, used in
            preserveThumbnail(of: file, used: used)
        }
        trimFiles(in: thumbnails, to: thumbnailBudget) { _, _ in }
    }

    private func preserveThumbnail(of file: URL, used: Date) {
        let sourceDigest = file.lastPathComponent
        guard let bytes = CardCueCatalogCache.read(file, limit: CardCueCatalogWire.maxAssetBytes),
              let image = CardCueCatalogWire.decodeImage(bytes, matching: sourceDigest, maxPixelSize: Self.thumbnailPixelSize)
        else { return }

        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return }

        let png = output as Data
        let thumbnail = Thumbnail(sourceDigest: sourceDigest, digest: CardCueCatalogWire.digest(png), bytes: png)
        guard let data = try? JSONEncoder().encode(thumbnail), data.count <= Self.maxThumbnailBytes else { return }
        let destinationFile = thumbnails.appendingPathComponent(sourceDigest)
        if (try? CardCueCatalogCache.write(data, to: destinationFile)) != nil {
            CardCueCatalogCache.markUsed(destinationFile, at: used)
        }
    }

    private func trimFiles(in directory: URL, to limit: Int, beforeRemoving: (URL, Date) -> Void) {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles
        ) else { return }
        let entries = files.compactMap { file -> (url: URL, size: Int, used: Date)? in
            guard let values = try? file.resourceValues(forKeys: keys),
                  values.isRegularFile == true, let size = values.fileSize else { return nil }
            return (file, size, values.contentModificationDate ?? .distantPast)
        }
        var size = entries.reduce(0) { $0 + $1.size }
        guard size > limit else { return }
        for entry in entries.sorted(by: { $0.used < $1.used }) where size > limit {
            beforeRemoving(entry.url, entry.used)
            if (try? FileManager.default.removeItem(at: entry.url)) != nil { size -= entry.size }
        }
    }
}

@MainActor
final class CardCueBrandCatalog: ObservableObject {
    static let shared = CardCueBrandCatalog(cacheDirectory: CardCueCatalogCache.directory) { path, limit in
        guard let url = URL(string: CardCueCatalogWire.artworkOrigin.absoluteString + path) else {
            throw URLError(.badURL)
        }
        return try await CardCueCatalogTransport.shared.fetch(url, limit: limit, isJSON: true)
    }
    private static let storageKey = "CardCueBrandCatalog.validated.v1.NL"
    private static let successKey = "CardCueBrandCatalog.lastSuccess.v2.NL"

    private struct Cache: Codable, Sendable {
        let manifest: CardCueCatalogWire.Manifest
        let bytes: Data

        nonisolated func index() async -> CardCueCatalogWire.Index? {
            await Task.detached(priority: .utility) {
                CardCueCatalogWire.read(manifest, bytes: bytes)
            }.value
        }
    }

    private enum Directory: String, Sendable {
        case usIssuers, libraryArtwork

        var path: String {
            self == .usIssuers ? CardCueCatalogWire.usDirectoryPath : CardCueCatalogWire.libraryArtworkPath
        }

        var indexPath: String { self == .usIssuers ? "issuers.json" : "artwork.json" }
    }

    private enum DirectoryIndex: Sendable {
        case usIssuers(CardCueCatalogWire.Index)
        case libraryArtwork(CardCueCatalogWire.LibraryArtworkIndex)
    }

    private struct DirectoryCache: Codable, Sendable {
        let manifest: CardCueCatalogWire.USManifest
        let bytes: Data

        func index(for directory: Directory) -> DirectoryIndex? {
            switch directory {
            case .usIssuers: CardCueCatalogWire.read(manifest, bytes: bytes).map(DirectoryIndex.usIssuers)
            case .libraryArtwork: CardCueCatalogWire.readLibraryArtwork(manifest, bytes: bytes).map(DirectoryIndex.libraryArtwork)
            }
        }
    }

    @Published private var index: CardCueCatalogWire.Index?
    @Published private var usIndex: CardCueCatalogWire.Index?
    @Published private var libraryArtworkIndex: CardCueCatalogWire.LibraryArtworkIndex?
    private var directoryRevisions: [Directory: String] = [:]
    private var directoryRetryAfter: [Directory: Date] = [:]
    private var installed: CardCueCatalogWire.Manifest?
    private var checking = false
    private var retryAfter = Date.distantPast
    private var loadedCache = false
    private var stylesByLabel: [String: CardCueBrandStyle?] = [:]
    private let defaults = UserDefaults.standard
    private let cacheDirectory: URL
    private let fetch: @Sendable (String, Int) async throws -> Data

    init(cacheDirectory: URL, fetch: @escaping @Sendable (String, Int) async throws -> Data) {
        self.cacheDirectory = cacheDirectory
        self.fetch = fetch
    }

    func style(_ label: String) -> CardCueBrandStyle? {
        guard !label.isEmpty, label.utf8.count <= 400 else { return nil }
        if let cached = stylesByLabel[label] { return cached }
        let existing = index?.style(label)
        let usStyle = usIndex?.canonicalStyle(label)
        let style = usStyle?.asset != nil ? usStyle : existing ?? usStyle
        if stylesByLabel.count >= 1_024 { stylesByLabel.removeAll(keepingCapacity: true) }
        stylesByLabel[label] = .some(style)
        return style
    }

    func style(website: String?) -> CardCueBrandStyle? {
        guard let website, let host = CardCueCatalogWire.host(from: website) else { return nil }
        return usIndex?.domains[host] ?? index?.domains[host]
    }

    func libraryArtworkChoices(for card: CardModel) -> [CardCueCatalogWire.ArtworkChoice] {
        libraryArtworkIndex?.options(labels: card.cueBrandLabels, website: card.metadata["websiteUrl"]) ?? []
    }

    func libraryArtworkAsset(_ id: String) -> CardCueCatalogWire.Asset? {
        libraryArtworkIndex?.asset(id)
    }

    func refreshLibraryArtworkIfDue() async {
        await refreshDirectory(.libraryArtwork)
    }

    private func install(_ cache: Cache, index parsed: CardCueCatalogWire.Index) {
        installed = cache.manifest
        stylesByLabel.removeAll(keepingCapacity: true)
        index = parsed
    }

    func refreshIfDue() async {
        async let existing: Void = refreshBrandCatalog()
        async let us: Void = refreshDirectory(.usIssuers)
        async let libraryArtwork: Void = refreshLibraryArtworkIfDue()
        _ = await (existing, us, libraryArtwork)
    }

    private func refreshBrandCatalog() async {
        guard !checking, retryAfter <= .now else { return }
        checking = true
        defer { checking = false }
        if !loadedCache {
            loadedCache = true
            if let serialized = defaults.data(forKey: Self.storageKey),
               serialized.count <= CardCueCatalogWire.maxSnapshotBytes * 2,
               let cache = try? JSONDecoder().decode(Cache.self, from: serialized),
               let parsed = await cache.index() {
                install(cache, index: parsed)
            }
        }
        if installed != nil, let last = defaults.object(forKey: Self.successKey) as? Date,
           (0..<3_600).contains(Date().timeIntervalSince(last)) { return }
        guard !Task.isCancelled else { return }
        retryAfter = .now.addingTimeInterval(60)

        do {
            let manifestBytes = try await fetch(CardCueCatalogWire.manifestPath, 8_192)
            let incoming = try JSONDecoder().decode(CardCueCatalogWire.Manifest.self, from: manifestBytes)
            guard incoming.isValid else { return }
            if incoming.revision <= (installed?.revision ?? 0) {
                defaults.set(Date(), forKey: Self.successKey)
                return
            }
            let payloadBytes = try await fetch(incoming.artifactPath, incoming.size)
            let cache = Cache(manifest: incoming, bytes: payloadBytes)
            guard let parsed = await cache.index(), !Task.isCancelled else { return }
            let serialized = try JSONEncoder().encode(cache)
            defaults.set(serialized, forKey: Self.storageKey)
            defaults.set(Date(), forKey: Self.successKey)
            install(cache, index: parsed)
        } catch {
            if Task.isCancelled { retryAfter = .distantPast }
            // The last verified catalog remains usable. Never interrupt a scan.
        }
    }

    private func refreshDirectory(_ directory: Directory) async {
        guard directoryRetryAfter[directory, default: .distantPast] <= .now, !Task.isCancelled else { return }
        directoryRetryAfter[directory] = .distantFuture
        var retryDelay: TimeInterval = 60
        defer { directoryRetryAfter[directory] = Task.isCancelled ? nil : .now.addingTimeInterval(retryDelay) }

        let cacheURL = cacheDirectory.appendingPathComponent(directory.rawValue + ".json")
        if directoryRevisions[directory] == nil {
            let cached = await Task.detached(priority: .utility) { () -> (String, DirectoryIndex)? in
                let limit = CardCueCatalogWire.maxSnapshotBytes * 2
                guard let data = CardCueCatalogCache.read(cacheURL, limit: limit),
                      let cache = try? JSONDecoder().decode(DirectoryCache.self, from: data),
                      let index = cache.index(for: directory) else { return nil }
                return (cache.manifest.revision, index)
            }.value
            if let (revision, index) = cached { install(index, revision: revision, for: directory) }
        }

        guard !Task.isCancelled else { return }
        do {
            let manifestBytes = try await fetch(directory.path + "manifest.json", 8_192)
            let manifest = try JSONDecoder().decode(CardCueCatalogWire.USManifest.self, from: manifestBytes)
            guard manifest.validates(directory: directory.path, indexPath: directory.indexPath) else { return }
            if manifest.revision != directoryRevisions[directory] {
                let bytes = try await fetch(directory.path + "releases/\(manifest.revision)/" + manifest.index.path,
                                            manifest.index.bytes)
                let cache = DirectoryCache(manifest: manifest, bytes: bytes)
                let parsed = await Task.detached(priority: .utility) { () -> DirectoryIndex? in
                    guard let index = cache.index(for: directory) else { return nil }
                    if let data = try? JSONEncoder().encode(cache) {
                        try? CardCueCatalogCache.write(data, to: cacheURL)
                    }
                    return index
                }.value
                guard let parsed else { return }
                install(parsed, revision: manifest.revision, for: directory)
            }
            retryDelay = 3_600
        } catch {
            // Keep the last verified directory available while offline.
        }
    }

    private func install(_ index: DirectoryIndex, revision: String, for directory: Directory) {
        directoryRevisions[directory] = revision
        switch index {
        case .usIssuers(let index):
            stylesByLabel.removeAll(keepingCapacity: true)
            usIndex = index
        case .libraryArtwork(let index):
            libraryArtworkIndex = index
        }
    }
}
