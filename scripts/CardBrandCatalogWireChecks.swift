import Foundation

// Neutral model stub for the wire/decoder host test, never linked into an app.
final class CardModel {
    var name = ""
    var metadata: [String: String] = [:]
    var networkIds: [String] = []
    var barcodeType = StubBarcodeType.qr
}
enum StubBarcodeType { case qr, code128, ean13, upcA, pdf417, aztec, code39, itf }

@main
struct CatalogWireChecks {
    static func main() throws {
        let dir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        func load(_ filename: String) throws -> Data {
            try Data(contentsOf: dir.appendingPathComponent(filename))
        }
        let decoder = JSONDecoder()
        let fixture = try decoder.decode(CardCueCatalogWire.Manifest.self, from: load("fixture.manifest.json"))
        let fixtureBytes = try load("fixture.snapshot.json")
        let accepted = CardCueCatalogWire.read(fixture, bytes: fixtureBytes)
        precondition(accepted?.style("  Ｆｉｘｔｕｒｅ Market ")?.accentRGB == 0x0757A7)
        precondition(accepted?.style("fixture market")?.glyph == "bag.fill")
        precondition(accepted?.style("fixture market")?.typeDesign == .rounded)
        precondition(accepted?.style("Owner’s Fixture Market Membership Card")?.merchantID == "12345678-1234-1234-1234-123456789abc")
        precondition(accepted?.style("fixture market card 1234") == nil)
        let host = CardCueCatalogWire.host(from: "https://www.example.com/membership")!
        precondition(accepted?.domains[host]?.displayName == "Fixture Market")
        let logo = accepted?.style("Fixture Market")?.asset
        precondition(logo?.url.path.hasPrefix("/api/catalog/v1/assets/") == true)
        precondition(logo?.expiresAt == ISO8601DateFormatter().date(from: "2027-12-02T00:00:00Z"))
        let logoBytes = try load("fixture.logo.png")
        precondition(logo?.decodeImage(logoBytes)?.width == 1)
        precondition(logo?.decodeImage(logoBytes + Data([0])) == nil)
        var tampered = fixtureBytes
        tampered[tampered.startIndex] ^= 1
        precondition(CardCueCatalogWire.read(fixture, bytes: tampered) == nil)
        precondition(CardCueCatalogWire.read(fixture, bytes: fixtureBytes + Data([0])) == nil)

        let baseline = try decoder.decode(CardCueCatalogWire.Manifest.self, from: load("baseline.manifest.json"))
        let baselineBytes = try load("baseline.snapshot.json")
        let baselineIndex = CardCueCatalogWire.read(baseline, bytes: baselineBytes)
        precondition(baselineIndex != nil && baselineIndex?.style("Albert Heijn") == nil)
        let current = try decoder.decode(CardCueCatalogWire.Manifest.self, from: load("current.manifest.json"))
        let currentIndex = CardCueCatalogWire.read(current, bytes: try load("current.snapshot.json"))
        precondition(current.revision > baseline.revision)
        precondition(currentIndex?.style("AH Bonuskaart")?.accentRGB == 0x0079B5)
        precondition(currentIndex?.style("Planet Fitness Membership")?.glyph == "figure.run")
        precondition(currentIndex?.style("Planet Fitness Membership")?.accentRGB == nil)
        precondition(currentIndex?.style("Unknown Rewards Card 1234") == nil)
        let large = try decoder.decode(CardCueCatalogWire.Manifest.self, from: load("large.manifest.json"))
        precondition(large.size > 1024 * 1024)
        let largeIndex = CardCueCatalogWire.read(large, bytes: try load("large.snapshot.json"))
        precondition(largeIndex?.global.count == 2_500)
        precondition(largeIndex?.style("Fixture membership 2500")?.asset != nil)
        let artwork = try decoder.decode(CardCueCatalogWire.Manifest.self, from: load("artwork.manifest.json"))
        let artworkIndex = CardCueCatalogWire.read(artwork, bytes: try load("artwork.snapshot.json"))
        let albertHeijn = artworkIndex?.style("Owner’s Albert Heijn (Bonuskaart)")?.asset
        precondition(albertHeijn != nil && artworkIndex?.domains["ah.be"]?.asset == albertHeijn)
        precondition(artworkIndex?.style("Lidl Plus")?.asset != nil)
        precondition(artworkIndex?.style("Chuck E. Cheese Fun Pass Gift")?.asset != nil)
        precondition(artworkIndex?.style("Lidl Plaza Gym") == nil)
        let images = Set(artworkIndex?.profiles.values.compactMap(\.asset) ?? [])
        precondition(images.count == 25)
        let assetDirectory = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
        for image in images {
            precondition(image.url.scheme == "https")
            let bytes = try Data(contentsOf: assetDirectory.appendingPathComponent(image.url.lastPathComponent))
            precondition(image.decodeImage(bytes) != nil)
        }
        let logoHash = CardCueCatalogWire.digest(logoBytes)
        let official: [String: Any] = [
            "kind": "official-issuer-logo", "path": "images/\(logoHash).png", "sha256": logoHash,
            "checkedOn": "2026-12-06", "expiresOn": "2027-03-06"
        ]
        let generated: [String: Any] = [
            "kind": "issuer-name-fallback", "path": "images/\(logoHash).png", "sha256": logoHash
        ]
        let usRows: [[String: Any]] = [
            ["id": "US-0001", "name": "Fixture Market", "website": "https://www.example.com",
             "image": official, "program": ["name": "Fixture Membership"]],
            ["id": "US-0002", "name": "Pending Market", "image": NSNull()],
            ["id": "US-0003", "name": "Retired Tile Market", "image": generated],
            ["id": "US-0004", "name": "Shared Market", "image": official],
            ["id": "US-0005", "name": "Shared Market", "image": NSNull()]
        ]
        let usBytes = try JSONSerialization.data(withJSONObject: ["schemaVersion": 1, "market": "US", "issuers": usRows])
        let revision = CardCueCatalogWire.digest(usBytes)
        let base = CardCueCatalogWire.artworkOrigin.absoluteString + CardCueCatalogWire.usDirectoryPath
        let manifest = CardCueCatalogWire.USManifest(
            schemaVersion: 1, market: "US", revision: revision, sourceDate: "2026-12-06",
            baseUrl: base + "releases/\(revision)/",
            index: .init(path: "issuers.json", sha256: revision, bytes: usBytes.count)
        )
        let directory = CardCueCatalogWire.read(manifest, bytes: usBytes)
        precondition(directory?.style("Fixture Membership")?.asset?.decodeImage(logoBytes) != nil)
        precondition(directory?.domains["example.com"]?.asset?.url.absoluteString == manifest.baseUrl + "images/\(logoHash).png")
        precondition(directory?.style("Pending Market")?.asset == nil)
        precondition(directory?.style("Retired Tile Market")?.asset == nil)
        precondition(directory?.style("Shared Market") == nil)
        precondition(CardCueCatalogWire.read(manifest, bytes: usBytes + Data([0])) == nil)
        print("PASS catalog revisions, official-only U.S. artwork, asset hashes and decoding, and alias matching")
    }
}
