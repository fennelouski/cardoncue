import Foundation
import ImageIO
import UniformTypeIdentifiers

struct SharedCardInbox {
    static let appGroup = "group.com.nathanfennel.CardOnCue"
    static let maximumSourceBytes = 30 * 1024 * 1024
    static let maximumDrafts = 20
    let directory: URL

    enum InboxError: LocalizedError {
        case unavailable, invalidImage, full
        var errorDescription: String? {
            switch self {
            case .unavailable: String(localized: "The CardOnCue share inbox is unavailable.")
            case .invalidImage: String(localized: "Choose a supported image under 30 MB.")
            case .full: String(localized: "Open CardOnCue and review its pending imports first.")
            }
        }
    }

    struct Draft: Identifiable, Equatable {
        let id: UUID
        let url: URL
    }

    init(directory: URL) { self.directory = directory.standardizedFileURL.resolvingSymlinksInPath() }

    static func system() throws -> Self {
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) else {
            throw InboxError.unavailable
        }
        return Self(directory: container.appendingPathComponent("CardShareInbox-v1", isDirectory: true))
    }

    func items() throws -> [Draft] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ).sorted { $0.lastPathComponent < $1.lastPathComponent }.compactMap { file in
            guard file.pathExtension == "jpg", let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent) else { return nil }
            let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values.isRegularFile == true, values.isSymbolicLink == false else { return nil }
            return Draft(id: id, url: itemURL(id))
        }
    }

    @discardableResult
    func stage(attachment: URL) throws -> Draft {
        let info = try attachment.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard info.isRegularFile == true, let size = info.fileSize, (1...Self.maximumSourceBytes).contains(size),
              let source = CGImageSourceCreateWithURL(attachment as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 3200
              ] as CFDictionary) else { throw InboxError.invalidImage }
        guard try items().count < Self.maximumDrafts else { throw InboxError.full }
        let data = NSMutableData()
        guard let encoder = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw InboxError.invalidImage
        }
        // Encode pixels only; original EXIF/GPS and source filenames never enter the inbox.
        CGImageDestinationAddImage(encoder, image, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        guard CGImageDestinationFinalize(encoder) else { throw InboxError.invalidImage }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let id = UUID()
        let url = itemURL(id)
        #if os(iOS)
        try (data as Data).write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try (data as Data).write(to: url, options: .atomic)
        #endif
        return Draft(id: id, url: url)
    }

    func remove(_ draft: Draft) throws {
        let url = itemURL(draft.id)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let properties = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard properties.isRegularFile == true, properties.isSymbolicLink == false else { throw InboxError.invalidImage }
        try FileManager.default.removeItem(at: url)
    }

    private func itemURL(_ id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString).appendingPathExtension("jpg")
    }
}
