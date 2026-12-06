import Foundation
import Combine
import CryptoKit
import ImageIO
import SwiftUI

/// Represents different types of icons that can be used for cards
enum CardIconType: String, Codable, Sendable {
    case automatic // Auto-assigned based on business name
    case sfSymbol // SF Symbol with optional color
    case image // Custom image (from scan, library, or camera)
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


// Public merchant styling, independent of barcode data and private card metadata.
// Keep this as a small bundled fallback until the shared, reviewed catalog publishes it.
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

    func usingFallbackAppearance(_ fallback: Self?, includeAsset: Bool) -> Self {
        .init(merchantID: merchantID, displayName: displayName,
              glyph: glyph ?? fallback?.glyph, accentRGB: accentRGB ?? fallback?.accentRGB,
              typeDesign: typeDesign == .standard ? (fallback?.typeDesign ?? .standard) : typeDesign,
              asset: asset ?? (includeAsset ? fallback?.asset : nil))
    }

    static func match(_ name: String) -> Self? {
        let locale = Locale(identifier: "en_US_POSIX")
        // A saved label can begin with a person's possessive. Drop it only
        // for the local exact-alias comparison; never alter the saved title.
        let plainName = name.replacingOccurrences(
            of: #"^\s*[\p{L}][\p{L} .-]{0,45}['’]s\s+"#,
            with: "", options: [.regularExpression, .caseInsensitive]
        )
        func key(_ value: String) -> String {
            value.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: locale)
                .lowercased(with: locale)
                .split { !$0.isLetter && !$0.isNumber }
                .joined(separator: " ")
        }
        return matchKey(key(name)) ?? matchKey(key(plainName))
    }

    private static func matchKey(_ key: String) -> Self? {
        switch key {
        case "albert heijn", "albert heijn bonuskaart", "ah bonuskaart", "albert heijn bonus", "ah bonus",
            "albert heijn to go", "ah to go":
            return .init(merchantID: "albert-heijn", displayName: "Albert Heijn", glyph: "cart.fill", accentRGB: 0x0079B5, typeDesign: .rounded)
        case "lidl", "lidl plus", "lidl plus card", "lidl plus kaart":
            return .init(merchantID: "lidl", displayName: "Lidl", glyph: "basket.fill", accentRGB: 0x0055A4, typeDesign: .standard)
        case "chuck e cheese", "chuck e cheese fun gift", "chuck e cheese fun pass",
             "chuck e cheese fun pass gift", "chuck e cheese play pass":
            return .init(merchantID: "chuck-e-cheese", displayName: "Chuck E. Cheese",
                         glyph: "gamecontroller.fill", accentRGB: 0x6B459F, typeDesign: .rounded)
        case "elitch gardens", "elitch gardens pass", "elitch garden s pass",
             "elitch gardens season pass":
            return .init(merchantID: "elitch-gardens", displayName: "Elitch Gardens",
                         glyph: "ticket.fill", accentRGB: 0x20658A, typeDesign: .rounded)
        case "louisville library", "louisville library card":
            return .init(merchantID: "louisville-library-label", displayName: "Louisville Library",
                         glyph: "book.closed.fill", accentRGB: 0x33736B, typeDesign: .standard)
        case "starbucks", "starbucks card", "starbucks rewards":
            return .init(merchantID: "starbucks", displayName: "Starbucks",
                         glyph: "cup.and.saucer.fill", accentRGB: 0x006241, typeDesign: .rounded)
        case "rei", "rei co op", "rei co op membership":
            return .init(merchantID: "rei", displayName: "REI Co-op",
                         glyph: "tree.fill", accentRGB: 0x27392E, typeDesign: .standard)
        default:
            return nil
        }
    }
}

extension CardModel {
    @MainActor var cueBrandStyle: CardCueBrandStyle? {
        let fields = metadata
        let catalog = CardCueBrandCatalog.shared
        let labels = [fields["brandName"], name, fields["cueIssuerName"], fields["networkId"]].compactMap { $0 } + networkIds
        for label in labels {
            if let style = catalog.style(label) { return style }
        }
        return catalog.style(website: fields["websiteUrl"])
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

        @MainActor func style(in catalog: CardCueBrandCatalog) -> CardCueBrandStyle? {
            switch self {
            case .card(let card): return card.cueBrandStyle
            case .merchant(let name): return catalog.style(name)
            }
        }

        var fallbackSymbol: String {
            switch self {
            case .card(let card): return card.cueIdentifyingSymbol
            case .merchant: return "mappin.circle.fill"
            }
        }
    }

    @ObservedObject private var catalog = CardCueBrandCatalog.shared
    let source: Source
    let size: CGFloat
    var fallbackSymbol: String? = nil
    var usesLightTile = false
    @State private var loadedLogo: (asset: CardCueCatalogWire.Asset, image: CGImage)?

    var body: some View {
        let style = source.style(in: catalog)
        let accent = style?.accent ?? .secondary
        let asset = style?.asset
        let logo = loadedLogo.flatMap { loaded in
            loaded.asset == asset && loaded.asset.expiresAt > .now ? loaded.image : nil
        }
        RoundedRectangle(cornerRadius: size * 0.23)
            .fill(logo == nil && !usesLightTile ? accent.opacity(0.15) : .white)
            .overlay {
                if let logo {
                    Image(decorative: logo, scale: 1)
                        .resizable()
                        .scaledToFit()
                        .padding(size * 0.11)
                } else {
                    Image(systemName: style?.glyph ?? fallbackSymbol ?? source.fallbackSymbol)
                        .font(.system(size: size * 0.47, weight: .semibold))
                        .foregroundStyle(usesLightTile ? Color.black : Color.primary)
                }
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
            .task(id: asset) {
                loadedLogo = nil
                guard let asset, asset.expiresAt > .now,
                      let image = await CardCueCatalogAssets.shared.image(for: asset),
                      !Task.isCancelled, asset.expiresAt > .now else { return }
                loadedLogo = (asset, image)
                guard !asset.url.isFileURL else { return }
                try? await Task.sleep(for: .seconds(asset.expiresAt.timeIntervalSinceNow))
                if !Task.isCancelled { loadedLogo = nil }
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
            let prefix = CardCueCatalogWire.origin.absoluteString + "/api/catalog/v1/assets/"
            let value = url.absoluteString
            guard attribution == nil, value.hasPrefix(prefix),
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

        func decodeImage(_ bytes: Data) -> CGImage? {
            guard bytes.count <= CardCueCatalogWire.maxAssetBytes,
                  CardCueCatalogWire.digest(bytes) == url.deletingPathExtension().lastPathComponent,
                  let source = CGImageSourceCreateWithData(bytes as CFData, nil) else { return nil }
            return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 256,
                kCGImageSourceShouldCacheImmediately: true
            ] as CFDictionary)
        }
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

    static func bundledLogos(in bundle: Bundle) -> Index? {
        struct Logo: Decodable {
            let id: String
            let displayName: String
            let aliases: [String]
            let domains: [String]
            let sha256: String
            let appearance: Appearance?
        }
        struct Catalog: Decodable {
            let logos: [Logo]
        }

        let folder = "BrandLogos"
        guard let url = bundle.url(forResource: "catalog", withExtension: "json", subdirectory: folder),
              let data = try? Data(contentsOf: url),
              let catalog = try? JSONDecoder().decode(Catalog.self, from: data) else { return nil }

        var aliases: [String: CardCueBrandStyle] = [:]
        var domains: [String: CardCueBrandStyle] = [:]
        for logo in catalog.logos {
            let asset = bundle.url(forResource: logo.sha256, withExtension: "png", subdirectory: folder)
                .map { Asset(url: $0, expiresAt: .distantFuture) }
            let style = makeStyle(id: logo.id, displayName: logo.displayName, appearance: logo.appearance, asset: asset)
            for name in [logo.displayName, logo.id] + logo.aliases {
                guard add(style, key: bundledLogoKey(name), to: &aliases) else { return nil }
            }
            for domain in logo.domains {
                guard add(style, key: domain, to: &domains) else { return nil }
            }
        }
        return Index(scoped: [:], global: aliases, profiles: [:], domains: domains)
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
            let asset = isProfile ? nil : row.asset?.validated(reviewedOn: manifest.reviewedOn)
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
        }
        for domain in ambiguousDomains { domainOwners.removeValue(forKey: domain) }
        return Index(scoped: scoped, global: global, profiles: profiles.merging(scopedProfiles) { _, scoped in scoped },
                     domains: domainOwners)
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

    static func bundledLogoKey(_ value: String) -> String {
        normalized(value).split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }

    static func lookupKeys(_ value: String) -> [String] {
        let label = normalized(value)
        let issuer = label.replacingOccurrences(
            of: #"^[\p{L}][\p{L} .-]{0,45}?['’]s +"#, with: "", options: .regularExpression
        )
        let keys = label == issuer ? [label] : [label, issuer]
        return keys + keys.compactMap { key in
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
        config.urlCache = URLCache(memoryCapacity: 1_048_576, diskCapacity: 16_777_216, diskPath: "CueBrandAssets")
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 10
        session = URLSession(configuration: config, delegate: CueCatalogNoRedirects(), delegateQueue: nil)
    }

    func fetch(_ url: URL, limit: Int, isJSON: Bool) async throws -> Data {
        guard url.host == CardCueCatalogWire.origin.host, url.scheme == "https", url.query == nil else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        if isJSON {
            // The manifest can change independently of the locally installed revision.
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.setValue("application/json", forHTTPHeaderField: "Accept")
        } else {
            // Content-addressed bytes are reusable while the installed catalog approves the asset.
            request.cachePolicy = .returnCacheDataElseLoad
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

private actor CardCueCatalogAssets {
    static let shared = CardCueCatalogAssets()

    private var pending: [URL: Task<CGImage?, Never>] = [:]
    private let decoded = NSCache<NSURL, CGImage>()

    private init() {
        decoded.totalCostLimit = 12 * 1024 * 1024
    }

    func image(for asset: CardCueCatalogWire.Asset) async -> CGImage? {
        guard asset.expiresAt > .now else { return nil }
        if let image = decoded.object(forKey: asset.url as NSURL) { return image }
        if let task = pending[asset.url] { return await task.value }
        let task = Task { () -> CGImage? in
            let bytes: Data?
            if asset.url.isFileURL {
                bytes = try? Data(contentsOf: asset.url)
            } else {
                bytes = try? await CardCueCatalogTransport.shared.fetch(
                    asset.url, limit: CardCueCatalogWire.maxAssetBytes, isJSON: false
                )
            }
            return bytes.flatMap(asset.decodeImage)
        }
        pending[asset.url] = task
        let image = await task.value
        pending[asset.url] = nil
        if let image {
            decoded.setObject(image, forKey: asset.url as NSURL, cost: image.bytesPerRow * image.height)
        }
        return image
    }
}

@MainActor
final class CardCueBrandCatalog: ObservableObject {
    static let shared = CardCueBrandCatalog()
    private static let bundled = CardCueCatalogWire.bundledLogos(in: .main)
    private static let storageKey = "CardCueBrandCatalog.validated.v1.NL"
    private static let successKey = "CardCueBrandCatalog.lastSuccess.v1.NL"

    private struct Cache: Codable, Sendable {
        let manifest: CardCueCatalogWire.Manifest
        let bytes: Data

        nonisolated func index() async -> CardCueCatalogWire.Index? {
            await Task.detached(priority: .utility) {
                CardCueCatalogWire.read(manifest, bytes: bytes)
            }.value
        }
    }

    @Published private var index: CardCueCatalogWire.Index?
    private var installed: CardCueCatalogWire.Manifest?
    private var checking = false
    private var retryAfter = Date.distantPast
    private var loadedCache = false
    private var stylesByLabel: [String: CardCueBrandStyle?] = [:]
    private let defaults = UserDefaults.standard

    private init() {}

    func style(_ label: String) -> CardCueBrandStyle? {
        guard !label.isEmpty, label.utf8.count <= 400 else { return nil }
        if let cached = stylesByLabel[label] { return cached }
        let bundled = CardCueCatalogWire.lookupKeys(label).lazy.compactMap {
            Self.bundled?.global[CardCueCatalogWire.bundledLogoKey($0)]
        }.first ?? CardCueBrandStyle.match(label)
        let style: CardCueBrandStyle?
        if let published = index?.canonicalStyle(label) {
            style = published.usingFallbackAppearance(bundled, includeAsset: false)
        } else {
            style = index?.style(label)?.usingFallbackAppearance(bundled, includeAsset: true) ?? bundled
        }
        if stylesByLabel.count >= 1_024 { stylesByLabel.removeAll(keepingCapacity: true) }
        stylesByLabel[label] = .some(style)
        return style
    }

    func style(website: String?) -> CardCueBrandStyle? {
        guard let website, let host = CardCueCatalogWire.host(from: website) else { return nil }
        let bundled = Self.bundled?.domains[host]
        return index?.domains[host]?.usingFallbackAppearance(bundled, includeAsset: false) ?? bundled
    }

    private func install(_ cache: Cache, index parsed: CardCueCatalogWire.Index) {
        installed = cache.manifest
        stylesByLabel.removeAll(keepingCapacity: true)
        index = parsed
    }

    func refreshIfDue() async {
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
            let manifestBytes = try await fetch(CardCueCatalogWire.manifestPath, limit: 8_192)
            let incoming = try JSONDecoder().decode(CardCueCatalogWire.Manifest.self, from: manifestBytes)
            guard incoming.isValid else { return }
            if incoming.revision <= (installed?.revision ?? 0) {
                defaults.set(Date(), forKey: Self.successKey)
                return
            }
            let payloadBytes = try await fetch(incoming.artifactPath, limit: incoming.size)
            let cache = Cache(manifest: incoming, bytes: payloadBytes)
            guard let parsed = await cache.index(), !Task.isCancelled else { return }
            let serialized = try JSONEncoder().encode(cache)
            defaults.set(serialized, forKey: Self.storageKey)
            defaults.set(Date(), forKey: Self.successKey)
            install(cache, index: parsed)
        } catch {
            if Task.isCancelled { retryAfter = .distantPast }
            // The cached (or bundled) design remains usable. Never interrupt a scan.
        }
    }

    private func fetch(_ path: String, limit: Int) async throws -> Data {
        guard let url = URL(string: path, relativeTo: CardCueCatalogWire.origin)?.absoluteURL else {
            throw URLError(.badURL)
        }
        return try await CardCueCatalogTransport.shared.fetch(url, limit: limit, isJSON: true)
    }
}
