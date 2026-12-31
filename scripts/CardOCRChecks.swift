import CoreGraphics
import Foundation

// No inference service is called. Only the local fast path is under test.
enum CardIntelligence {
    static func refine(_ parsed: inout ParsedCardData, ocrText: String) async {}
}
struct BatchLocationContext { let locationName: String }

@main struct CardOCRChecks {
    static func main() async {
        typealias Result = VisionOCRService.OCRResult
        var count = 0
        func check(_ ok: Bool, _ reason: String) {
            precondition(ok, reason)
            count += 1
        }
        let id = "000123456"
        let address = "345 Oak Street, Sampletown, CO 80027"
        let library = Result(allText: """
            Fixture Club
            000123456
            303.555.0100 | Sample-Library.org
            345 Oak Street
            Sampletown, CO 80027
            Signature
            Tabasco
            """, cardName: "Fixture Club", memberId: id, barcodeNumber: id,
            confidence: 1, detectedBarcodes: [])
        let parser = CardDataParser.shared
        let scan = await parser.parseFromVisionOCR(library)
        func values(_ type: OCRFieldType) -> [String] {
            scan.ocrData.segments.filter { $0.type == type }.map(\.value)
        }
        check(values(.memberId) == [id], "preserve printed identity once")
        check(values(.address) == [address], "identifier excluded from multi-line address")
        check(values(.website) == ["https://Sample-Library.org"], "hyphenated website")
        check(values(.phoneNumber) == ["(303) 555-0100"], "separate printed phone")
        check(!scan.parsed.extractedLocationNames.contains("Tabasco"), "ignore unrelated text")
        check(scan.barcodeBoundingBox == nil, "no inferred barcode box")
        let box = CGRect(x: 0.1, y: 0.2, width: 0.4, height: 0.3)
        let season = Result(allText: "Fixture Club\nGold Membership\n2025\nSEASON\nCustomer\n000123456",
                           cardName: "Fixture Club", memberId: id, barcodeNumber: id, confidence: 1,
                           detectedBarcodes: [.init(type: "qr", value: id, boundingBox: box)])
        let pass = await parser.parseFromVisionOCR(season, barcodePayload: id)
        let fields = pass.ocrData.segments
        check(fields.contains { $0.type == .membershipLevel && $0.value == "Gold Membership" }, "level")
        check(fields.contains { $0.type == .season && $0.value == "2025" }, "season")
        check(!fields.contains { $0.type == .address || $0.type == .pin }, "no spurious address or PIN")
        check(!fields.contains { $0.type == .other && $0.value == "SEASON" }, "filter labels")
        check(pass.barcodeBoundingBox == box, "exact code identifies the right box")
        let mismatch = await parser.parseFromVisionOCR(season, barcodePayload: "123456")
        check(mismatch.barcodeBoundingBox == nil, "no box on a partial code")
        let match = RapidSaveService.matchesPrintedCode
        check(match(id, "ID: " + id), "independent matching print")
        for other in ["123456", "0001234567", "1000123456", "A000123456", "000123456B", "000 123 456"] {
            check(!match(id, other), "no boost on a partial or different identifier")
        }
        check(!match("2025", "2025"), "no boost for a year")
        check(!match("SAMPLE-ID", "SAMPLE-ID"), "no boost for arbitrary text")
        let parsed = ParsedCardData(cardName: "Costco", personName: "Fixture", personNameConfidence: 1)
        func decision(_ code: String, batch: BatchLocationContext? = nil) async -> RapidSaveService.SaveDecision {
            await RapidSaveService.shared.evaluateSave(ocrResult: library, parsedData: parsed,
                                                        batchContext: batch, decodedPayload: code)
        }
        check(await decision(id).shouldAutoSave, "strong matching print can still pass the usual threshold")
        check(!(await decision("100123456").shouldAutoSave), "an unconfirmed code goes to review")
        check(await decision("100123456", batch: .init(locationName: "Selected branch")).suggestedName
              == "Fixture's Selected branch", "explicit batch context still applies")
        print("PASS \(count) local OCR checks for card identity, addresses, printed codes and review decisions")
    }
}
