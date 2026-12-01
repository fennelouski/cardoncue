import Foundation

// Neutral model stub for the wire/decoder host test, never linked into an app.
final class CardModel {
    var name = ""
    var metadata: [String: String] = [:]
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
        precondition(accepted?.style("fixture market card 1234") == nil)
        var tampered = fixtureBytes
        tampered[tampered.startIndex] ^= 1
        precondition(CardCueCatalogWire.read(fixture, bytes: tampered) == nil)
        precondition(CardCueCatalogWire.read(fixture, bytes: fixtureBytes + Data([0])) == nil)

        let baseline = try decoder.decode(CardCueCatalogWire.Manifest.self, from: load("baseline.manifest.json"))
        let baselineBytes = try load("baseline.snapshot.json")
        let baselineIndex = CardCueCatalogWire.read(baseline, bytes: baselineBytes)
        precondition(baselineIndex != nil && baselineIndex?.style("Albert Heijn") == nil)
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
        precondition(CardCueCatalogWire.manifestPath == "/api/catalog/v1/manifests/global.json")
        precondition(fixture.market == "GLOBAL")
        precondition(accepted?.style("Colorado Fixture Market")?.reviewedAsset?.url.hasSuffix("/example-1.png") == true)
        precondition(accepted?.style("Shared Label") == nil)
        let old = try decoder.decode(CardCueCatalogWire.Manifest.self, from: load("old.manifest.json"))
        let oldBytes = try load("old.snapshot.json")
        precondition(CardCueCatalogWire.read(old, bytes: oldBytes) == nil)
        print("PASS server-generated fixture + baseline decoded, strict matching, styling, tamper/size rejection, offline fallback")
    }
}
