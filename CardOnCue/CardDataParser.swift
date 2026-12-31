import CoreGraphics
import Foundation

struct ParsedCardData {
    var cardName: String?
    var personName: String?
    var personNameConfidence: Float?
    var extractedLocationNames: [String]
    var rawText: [String]
    /// Filled by Apple Intelligence when available (see `CardIntelligence`).
    var membershipLevel: String?
    var expirationDate: Date?

    init(cardName: String? = nil, personName: String? = nil, personNameConfidence: Float? = nil, extractedLocationNames: [String] = [], rawText: [String] = []) {
        self.cardName = cardName
        self.personName = personName
        self.personNameConfidence = personNameConfidence
        self.extractedLocationNames = extractedLocationNames
        self.rawText = rawText
    }
}

struct CardScanAnalysis {
    let parsed: ParsedCardData
    let ocrData: OCRData
    let barcodeBoundingBox: CGRect?
}

class CardDataParser {
    static let shared = CardDataParser()

    private let nameKeywords = ["name", "cardholder", "belongs to", "issued to"]

    let commonBusinessChains = [
        "Costco", "Sam's Club", "BJ's", "BJ's Wholesale",
        "LA Fitness", "24 Hour Fitness", "Planet Fitness", "Anytime Fitness", "Gold's Gym",
        "Kroger", "Safeway", "Albertsons", "Publix", "Whole Foods", "Trader Joe's",
        "Target", "Walmart", "Walgreens", "CVS",
        "Starbucks", "Panera", "Chipotle",
        "Best Buy", "Home Depot", "Lowe's",
        "AMC", "Regal", "Cinemark"
    ]

    private let locationKeywords = ["branch", "store", "location", "at"]
    private let companySuffixes = ["LLC", "Inc", "Corp", "Corporation", "Ltd", "Limited", "Co"]
    private let invalidNameWords = ["membership", "member", "gold", "silver", "bronze", "platinum", "level", "tier", "card", "program", "rewards", "points", "club", "account", "status", "ship"]

    private init() {}

    func parseFromVisionOCR(
        _ ocrResult: VisionOCRService.OCRResult,
        barcodePayload: String? = nil
    ) async -> CardScanAnalysis {
        let textLines = ocrResult.allText.components(separatedBy: .newlines)
        var parsed = ParsedCardData(
            cardName: ocrResult.cardName,
            rawText: textLines
        )

        let personNameResult = inferPersonNameWithConfidence(from: textLines)
        parsed.personName = personNameResult.name
        parsed.personNameConfidence = personNameResult.confidence

        parsed.extractedLocationNames = extractLocationNames(from: textLines)

        // OCR text may include account numbers, names and private addresses.
        // Keep it local. The user can start a separate search in the place editor.
        await CardIntelligence.refine(&parsed, ocrText: ocrResult.allText)

        let segments = OCRSegmentDetector.shared.detectSegments(from: ocrResult, parsedData: parsed)
        let barcodeBox = barcodePayload.flatMap { payload in
            ocrResult.detectedBarcodes.first { $0.value?.utf8.elementsEqual(payload.utf8) == true }?.boundingBox
        }
        return CardScanAnalysis(
            parsed: parsed,
            ocrData: OCRData(fullText: ocrResult.allText, segments: segments, confidence: ocrResult.confidence),
            barcodeBoundingBox: barcodeBox
        )
    }

    /// Extract person name with confidence score using multi-heuristic approach
    private func inferPersonNameWithConfidence(from textLines: [String]) -> (name: String?, confidence: Float) {
        var candidates: [(name: String, confidence: Float)] = []

        // Heuristic 1: Keyword proximity (highest confidence)
        for (index, line) in textLines.enumerated() {
            let lowercased = line.lowercased()

            for keyword in nameKeywords {
                if lowercased.contains(keyword) {
                    // Try extracting after colon
                    let components = line.components(separatedBy: ":")
                    if components.count > 1 {
                        let name = components[1].trimmingCharacters(in: .whitespaces)
                        if isValidPersonName(name) {
                            candidates.append((name: name, confidence: 0.9))
                        }
                    }

                    // Try extracting by removing keyword
                    let withoutKeyword = line.replacingOccurrences(of: keyword, with: "", options: .caseInsensitive)
                        .trimmingCharacters(in: .whitespaces)
                    if isValidPersonName(withoutKeyword) {
                        candidates.append((name: withoutKeyword, confidence: 0.85))
                    }

                    // NEW: Check next line if current line is just the keyword
                    let trimmedLine = line.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmedLine.lowercased() == keyword.lowercased() || trimmedLine.count < 15 {
                        // This line might be just a label, check next line
                        if index + 1 < textLines.count {
                            let nextLine = textLines[index + 1].trimmingCharacters(in: .whitespacesAndNewlines)
                            if isValidPersonName(nextLine) {
                                candidates.append((name: nextLine, confidence: 0.95))
                            }
                        }
                    }
                }
            }
        }

        // Heuristic 2: Look for proper case names (but with lower priority than keyword-based)
        for textLine in textLines {
            if isValidPersonName(textLine) && isProperCase(textLine) {
                let score = scorePersonNameCandidate(textLine)
                if score > 0.5 {
                    candidates.append((name: textLine, confidence: score * 0.8)) // Reduced priority
                }
            }
        }

        // Return highest confidence candidate
        if let bestCandidate = candidates.max(by: { $0.confidence < $1.confidence }) {
            return (name: bestCandidate.name, confidence: bestCandidate.confidence)
        }

        return (name: nil, confidence: 0.0)
    }

    /// Check if text is a valid person name
    private func isValidPersonName(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        // Length check: 2-50 characters (allow single letter last names like "Emma F")
        guard trimmed.count >= 2 && trimmed.count <= 50 else { return false }

        // Word count: 1-5 words typical for names (allow single letter abbreviations)
        let words = trimmed.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
        guard words.count >= 1 && words.count <= 5 else { return false }

        // Filter out: numbers
        guard trimmed.rangeOfCharacter(from: .decimalDigits) == nil else { return false }

        // Filter out: company suffixes
        for suffix in companySuffixes {
            if trimmed.hasSuffix(suffix) {
                return false
            }
        }

        // Filter out: invalid name words (membership-related terms)
        let lowercased = trimmed.lowercased()
        for invalidWord in invalidNameWords {
            if lowercased.contains(invalidWord) {
                return false
            }
        }

        return true
    }

    /// Check if text is in proper case (Title Case)
    private func isProperCase(_ text: String) -> Bool {
        let words = text.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
        guard !words.isEmpty else { return false }

        for word in words {
            // Skip short words like "de", "von", etc.
            if word.count <= 2 { continue }

            // Check if first letter is uppercase
            guard let firstChar = word.first, firstChar.isUppercase else {
                return false
            }
        }

        return true
    }

    /// Score person name candidate based on multiple factors
    private func scorePersonNameCandidate(_ text: String) -> Float {
        var score: Float = 0.3 // Base score

        // Proper case adds confidence
        if isProperCase(text) {
            score += 0.3
        }

        // Word count: 2-3 words is typical
        let wordCount = text.components(separatedBy: .whitespaces).filter { !$0.isEmpty }.count
        if wordCount == 2 || wordCount == 3 {
            score += 0.2
        }

        return min(score, 1.0)
    }

    /// Extract location names from card text
    private func extractLocationNames(from textLines: [String]) -> [String] {
        var locations = Set<String>()

        // Search for common business chains
        for line in textLines {
            for chain in commonBusinessChains {
                if line.localizedCaseInsensitiveContains(chain) {
                    locations.insert(chain)
                }
            }
        }

        // Search for location keywords
        for line in textLines {
            let lowercased = line.lowercased()
            for keyword in locationKeywords {
                if lowercased.contains(keyword) {
                    // Extract text around the keyword
                    let components = line.components(separatedBy: CharacterSet.alphanumerics.inverted)
                    let filtered = components.filter { $0.count > 3 }
                    if let locationText = filtered.first {
                        locations.insert(locationText)
                    }
                }
            }
        }

        return Array(locations)
    }
}
