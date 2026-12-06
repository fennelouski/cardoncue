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
        precondition(CardCueBrandStyle.match("AH Bonuskaart")?.merchantID == "albert-heijn")
        precondition(CardCueBrandStyle.match("Lidl Plus")?.merchantID == "lidl")
        precondition(CardCueBrandStyle.match("Lidl Plaza Gym") == nil)
        precondition(CardCueBrandStyle.match("Chuck E. Cheese Fun Pass Gift")?.glyph == "gamecontroller.fill")
        precondition(CardCueBrandStyle.match("Elitch Garden’s Pass")?.merchantID == "elitch-gardens")
        precondition(CardCueBrandStyle.match("Owner’s Elitch Garden’s Pass")?.displayName == "Elitch Gardens")
        precondition(CardCueBrandStyle.match("Owner's Elitch Gardens Pass")?.merchantID == "elitch-gardens")
        precondition(CardCueBrandStyle.match("Owner’s Louisville Library")?.glyph == "book.closed.fill")
        precondition(CardCueBrandStyle.match("Other Louisville Library Chapter 123") == nil)
        precondition(CardCueBrandStyle.match("Elitch Gardens Unknown Card") == nil)
        print("PASS current publication, prior revision, canonical asset/domain, profile styling, strict matching, and snapshot integrity")
    }
}
