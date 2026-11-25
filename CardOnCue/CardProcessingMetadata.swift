import Foundation

/// Metadata about the image processing operation
struct ProcessingMetadata: Sendable {
    let algorithmVersion: String
    let detectionConfidence: Float
    let cornersDetected: [[Double]]
    let processingTimeMs: Int
    let enhancementsApplied: [String]
    let originalDimensions: ImageDimensions
    let processedDimensions: ImageDimensions?
}

// MARK: - Codable Conformance
extension ProcessingMetadata: Codable {
    enum CodingKeys: String, CodingKey {
        case algorithmVersion, detectionConfidence, cornersDetected, processingTimeMs, enhancementsApplied, originalDimensions, processedDimensions
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        algorithmVersion = try container.decode(String.self, forKey: .algorithmVersion)
        detectionConfidence = try container.decode(Float.self, forKey: .detectionConfidence)
        cornersDetected = try container.decode([[Double]].self, forKey: .cornersDetected)
        processingTimeMs = try container.decode(Int.self, forKey: .processingTimeMs)
        enhancementsApplied = try container.decode([String].self, forKey: .enhancementsApplied)
        originalDimensions = try container.decode(ImageDimensions.self, forKey: .originalDimensions)
        processedDimensions = try container.decodeIfPresent(ImageDimensions.self, forKey: .processedDimensions)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(algorithmVersion, forKey: .algorithmVersion)
        try container.encode(detectionConfidence, forKey: .detectionConfidence)
        try container.encode(cornersDetected, forKey: .cornersDetected)
        try container.encode(processingTimeMs, forKey: .processingTimeMs)
        try container.encode(enhancementsApplied, forKey: .enhancementsApplied)
        try container.encode(originalDimensions, forKey: .originalDimensions)
        try container.encodeIfPresent(processedDimensions, forKey: .processedDimensions)
    }
}

struct ImageDimensions: Codable, Sendable {
    let width: Int
    let height: Int
}
