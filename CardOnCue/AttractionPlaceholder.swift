import CoreGraphics
import Foundation
import ImageIO

/// Artwork available even before the attraction directory or its photo can be reached.
enum AttractionPlaceholder {
    private struct Entry: Decodable {
        let id: String
        let categories: [String]
    }

    private static let directory = Bundle.main.resourceURL?.appendingPathComponent(
        "AttractionPlaceholders", isDirectory: true
    )
    private static let entries: [Entry] = {
        guard let url = directory?.appendingPathComponent("manifest.json"),
              let bytes = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: bytes)) ?? []
    }()
    private static let ids = Set(entries.map(\.id))
    private static let artwork = NSCache<NSString, CGImage>()

    static func image(for card: CardModel) -> CGImage? {
        id(for: card).flatMap(image(id:))
    }

    static func image(id: String) -> CGImage? {
        guard ids.contains(id),
              let url = directory?.appendingPathComponent(id + ".png") else { return nil }
        if let cached = artwork.object(forKey: id as NSString) { return cached }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        artwork.totalCostLimit = 3 * 1024 * 1024
        artwork.setObject(image, forKey: id as NSString, cost: image.height * image.bytesPerRow)
        return image
    }

    static func id(for card: CardModel) -> String? {
        if let id = card.metadata["attractionPlaceholderID"], ids.contains(id) { return id }
        if let category = card.metadata["attractionCategory"],
           let match = entries.first(where: { $0.categories.contains(category) }) {
            return match.id
        }

        let labels = [card.name, card.metadata["brandName"], card.locationName].compactMap { $0 }
        let words = " " + labels.joined(separator: " ").lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ") + " "
        if words.contains(" photopass ") || words.contains(" photo pass ") { return "camera" }
        if words.contains(" elitch gardens ") { return "roller-coaster" }
        if words.contains(" disneyland ") { return "park-castle" }

        let terms = [
            ("water park", "water-wave"), ("theme park", "roller-coaster"), ("amusement park", "roller-coaster"),
            ("botanical garden", "garden"), ("planetarium", "telescope"), ("observatory", "telescope"),
            ("aquarium", "tropical-fish"), ("zoo", "lion"), ("museum", "museum"),
            ("miniature golf", "miniature-golf"), ("escape room", "puzzle"), ("ski resort", "mountains"),
        ]
        return terms.first { words.contains(" " + $0.0 + " ") }?.1
    }
}
