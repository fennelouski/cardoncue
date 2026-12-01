import Foundation
import Combine
import CryptoKit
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
    let glyph: String
    let accentRGB: UInt32
    let typeDesign: TypeDesign
    var reviewedAsset: CardCueCatalogWire.ReviewedAsset? = nil

    enum TypeDesign: Equatable, Sendable { case standard, rounded, serif, monospaced }

    var accent: Color {
        Color(red: Double((accentRGB >> 16) & 255) / 255,
              green: Double((accentRGB >> 8) & 255) / 255,
              blue: Double(accentRGB & 255) / 255)
    }

    var panelAccent: Color {
        let r = Double((accentRGB >> 16) & 255) / 255
        let g = Double((accentRGB >> 8) & 255) / 255
        let b = Double(accentRGB & 255) / 255
        // Preserve hue but cap the brightest channel so even a white catalog
        // accent stays readable behind white copy and the decorative watermark.
        let peak = max(r, g, b)
        let scale = peak > 0 ? min(0.55, 0.33 / peak) : 1
        return Color(red: r * scale, green: g * scale, blue: b * scale)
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
        case "louisville public library colorado", "louisville public library co":
            return .init(merchantID: "louisville-public-library-co", displayName: "Louisville Public Library",
                         glyph: "book.closed.fill", accentRGB: 0x33736B, typeDesign: .standard)
        case "high plains library district", "erie community library":
            return .init(merchantID: "high-plains-library-district", displayName: "High Plains Library District",
                         glyph: "book.closed.fill", accentRGB: 0x254E73, typeDesign: .standard)
        case "louisville library", "louisville library card":
            return .init(merchantID: "louisville-library-label", displayName: "Louisville Library",
                         glyph: "book.closed.fill", accentRGB: 0x33736B, typeDesign: .standard)
        default:
            return nil
        }
    }
}

extension CardModel {
    @MainActor var cueBrandStyle: CardCueBrandStyle? {
        // Local resolution: never transmit card text. Do not guess from a saved location.
        let label = metadata["brandName"].flatMap { $0.isEmpty ? nil : $0 } ?? name
        if let style = CardCueBrandCatalog.shared.style(label) ?? CardCueBrandStyle.match(label) {
            return style
        }
        return CardCueBrandCatalog.shared.style(name) ?? CardCueBrandStyle.match(name)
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
    @ObservedObject private var catalog = CardCueBrandCatalog.shared
    let card: CardModel
    let size: CGFloat
    var onDarkCard = false

    var body: some View {
        let style = card.cueBrandStyle
        let accent = style?.accent ?? .secondary
        RoundedRectangle(cornerRadius: size * 0.23)
            .fill(onDarkCard ? Color.white.opacity(0.18) : accent.opacity(0.15))
            .overlay {
                Image(systemName: style?.glyph ?? card.cueIdentifyingSymbol)
                    .font(.system(size: size * 0.47, weight: .semibold))
                    .foregroundStyle(onDarkCard ? Color.white : Color.primary)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Consumes public, versioned catalog data. No per-card network requests, no assets
/// downloaded on sight, and no access to CloudKit, personal cards, or contacts.
enum CardCueCatalogWire {
    static let manifestPath = "/api/catalog/v1/manifests/global.json"
    static let catalogScope = "GLOBAL"
    static let maxSize = 512 * 1024
    static let origin = URL(string: "https://cardoncue.nathanfennel.com")!

    struct Manifest: Codable {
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
            return schemaVersion == 1 && revision > 0 && market == CardCueCatalogWire.catalogScope && profile == "cardoncue"
                && (1...CardCueCatalogWire.maxSize).contains(size)
                && sha256.utf8.count == 64 && sha256.unicodeScalars.allSatisfy(hex.contains)
                && artifactPath == "/api/catalog/v1/snapshots/cardoncue/\(CardCueCatalogWire.catalogScope)/\(sha256).json"
                && etag == "\"\(sha256)\""
        }
    }

    struct Payload: Decodable {
        let schemaVersion: Int
        let market: String
        let profile: String
        let brands: [Brand]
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
        let asset: ReviewedAsset?
    }

    /// Only publisher-reviewed, expiring first-party assets. No issuer hotlinks,
    /// logos inferred from user-saved text, or credentials in asset requests.
    struct ReviewedAsset: Decodable, Equatable, Hashable, Sendable {
        let url: String
        let checkedOn: String
        let expiresOn: String
        let attribution: String?

        func path(today: Date = Date()) -> String? {
            var format = Date.ISO8601FormatStyle()
            format = format.year().month().day().dateSeparator(.dash)
            guard let checked = try? format.parse(checkedOn), let expiry = try? format.parse(expiresOn),
                  checked.formatted(format) == checkedOn, expiry.formatted(format) == expiresOn,
                  checked <= today, expiry > today,
                  let parts = URLComponents(string: url), parts.scheme == "https",
                  parts.host == CardCueCatalogWire.origin.host,
                  parts.user == nil, parts.password == nil, parts.port == nil,
                  parts.query == nil, parts.fragment == nil else { return nil }
            let path = parts.percentEncodedPath
            guard path.range(of: #"^/api/catalog/v1/assets/[A-Za-z0-9_-]{1,96}\.(?:png|webp|jpe?g)$"#,
                             options: .regularExpression) != nil else { return nil }
            return path
        }
    }

    struct Appearance: Decodable {
        struct Accent: Decodable { let background: String; let foreground: String }
        let accent: Accent?
        let glyphRole: String?
        let typographyToken: String?
    }

    struct Index {
        let brandsByAlias: [String: Brand]

        func style(_ name: String) -> CardCueBrandStyle? {
            let key = CardCueCatalogWire.normalized(name)
            guard let brand = brandsByAlias[key] else { return nil }
            let appearance = brand.appearance
            let fallback = CardCueBrandStyle.match(brand.displayName)
            let accent = appearance?.accent.flatMap { UInt32($0.background.dropFirst(), radix: 16) }
                ?? fallback?.accentRGB ?? 0x476483
            let glyph: String
            switch appearance?.glyphRole {
            case "shopping-bag": glyph = "bag.fill"
            case "gift": glyph = "gift.fill"
            case "book": glyph = "book.closed.fill"
            case "coffee": glyph = "cup.and.saucer.fill"
            case "ticket": glyph = "ticket.fill"
            case "game-controller": glyph = "gamecontroller.fill"
            default: glyph = fallback?.glyph ?? "creditcard.fill"
            }
            let type: CardCueBrandStyle.TypeDesign
            switch appearance?.typographyToken {
            case "system-rounded": type = .rounded
            case "system-serif": type = .serif
            case "system-monospace": type = .monospaced
            default: type = fallback?.typeDesign ?? .standard
            }
            return .init(merchantID: brand.id, displayName: brand.displayName, glyph: glyph,
                         accentRGB: accent, typeDesign: type, reviewedAsset: brand.asset)
        }
    }

    static func read(_ manifest: Manifest, bytes: Data) -> Index? {
        guard manifest.isValid, bytes.count == manifest.size else { return nil }
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        guard digest == manifest.sha256,
              let decoded = try? JSONDecoder().decode(Payload.self, from: bytes),
              decoded.schemaVersion == manifest.schemaVersion,
              decoded.market == manifest.market, decoded.profile == manifest.profile,
              decoded.brands.count <= 4_000 else { return nil }
        var ids: Set<UUID> = []
        var brandsByAlias: [String: Brand] = [:]
        for row in decoded.brands {
            guard let id = UUID(uuidString: row.id), ids.insert(id).inserted,
                  !row.displayName.isEmpty, row.displayName.count <= 100, row.aliases.count <= 100 else { return nil }
            if let accent = row.appearance?.accent {
                let valid = { (value: String) in value.count == 7 && value.first == "#"
                    && UInt32(value.dropFirst(), radix: 16) != nil }
                guard valid(accent.background), valid(accent.foreground) else { return nil }
            }
            for alias in row.aliases {
                let key = normalized(alias.label)
                guard !key.isEmpty, key.count <= 100 else { return nil }
                // Geography is provenance, not a filter on the device's location.
                if let country = alias.market {
                    guard country.range(of: #"^[A-Z]{2}$"#, options: .regularExpression) != nil else { return nil }
                }
                guard brandsByAlias[key]?.id == nil || brandsByAlias[key]?.id == row.id else { return nil }
                brandsByAlias[key] = row
            }
        }
        return Index(brandsByAlias: brandsByAlias)
    }

    static func normalized(_ value: String) -> String {
        value.precomposedStringWithCompatibilityMapping.lowercased(with: Locale(identifier: "en_US_POSIX"))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

private final class CueCatalogNoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? { nil }
}

@MainActor
final class CardCueBrandCatalog: ObservableObject {
    static let shared = CardCueBrandCatalog()
    private static let storageKey = "CardCueBrandCatalog.validated.v1.GLOBAL"
    private static let attemptKey = "CardCueBrandCatalog.lastAttempt.v1.GLOBAL"

    private struct Cache: Codable {
        let manifest: CardCueCatalogWire.Manifest
        let bytes: Data
    }

    @Published private var index: CardCueCatalogWire.Index?
    private var installed: CardCueCatalogWire.Manifest?
    private var checking = false
    private let defaults: UserDefaults
    private let session: URLSession
    private let artworkCache = NSCache<NSString, NSData>()

    private init() {
        defaults = .standard
        artworkCache.totalCostLimit = 4 * 1024 * 1024
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 15
        session = URLSession(configuration: config, delegate: CueCatalogNoRedirects(), delegateQueue: nil)

        if let serialized = defaults.data(forKey: Self.storageKey),
           serialized.count <= CardCueCatalogWire.maxSize * 2,
           let cache = try? JSONDecoder().decode(Cache.self, from: serialized),
           let parsed = CardCueCatalogWire.read(cache.manifest, bytes: cache.bytes) {
            installed = cache.manifest
            index = parsed
        }
    }

    func style(_ label: String) -> CardCueBrandStyle? { index?.style(label) }

    func refreshIfDue() async {
        guard !checking else { return }
        if let last = defaults.object(forKey: Self.attemptKey) as? Date,
           (0..<(6 * 3_600)).contains(Date().timeIntervalSince(last)) { return }
        checking = true
        defer { checking = false }
        defaults.set(Date(), forKey: Self.attemptKey)
        do {
            let manifestBytes = try await fetch(CardCueCatalogWire.manifestPath, limit: 8_192)
            let incoming = try JSONDecoder().decode(CardCueCatalogWire.Manifest.self, from: manifestBytes)
            guard incoming.isValid, incoming.revision > (installed?.revision ?? 0) else { return }
            let payloadBytes = try await fetch(incoming.artifactPath, limit: incoming.size)
            guard let parsed = CardCueCatalogWire.read(incoming, bytes: payloadBytes) else { return }
            let serialized = try JSONEncoder().encode(Cache(manifest: incoming, bytes: payloadBytes))
            defaults.set(serialized, forKey: Self.storageKey)
            installed = incoming
            index = parsed
        } catch {
            // The cached (or bundled) design remains usable. Never interrupt a scan.
        }
    }

    func reviewedArtwork(for asset: CardCueCatalogWire.ReviewedAsset) async -> Data? {
        guard let path = asset.path() else { return nil }
        let key = "\(path)|\(asset.checkedOn)|\(asset.expiresOn)" as NSString
        if let data = artworkCache.object(forKey: key) { return data as Data }
        guard let bytes = try? await fetch(path, limit: 256 * 1024, accept: "image/png,image/jpeg,image/webp"),
              !Task.isCancelled, asset.path() == path else { return nil }
        artworkCache.setObject(bytes as NSData, forKey: key, cost: bytes.count)
        return bytes
    }

    private func fetch(_ path: String, limit: Int, accept: String = "application/json") async throws -> Data {
        guard let url = URL(string: path, relativeTo: CardCueCatalogWire.origin)?.absoluteURL,
              url.host == CardCueCatalogWire.origin.host, url.scheme == "https", url.query == nil else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue(accept, forHTTPHeaderField: "Accept")
        let (stream, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.url == url,
              http.expectedContentLength <= Int64(limit),
              accept == "application/json" || http.mimeType.map({ ["image/png", "image/jpeg", "image/webp"].contains($0) }) == true else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in stream {
            guard data.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return data
    }
}
