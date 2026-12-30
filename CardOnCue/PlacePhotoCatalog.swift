import Foundation
import ImageIO

/// Read-only, first-party place thumbnails. Catalog keys are matched on-device.
actor PlacePhotoCatalog {
    static let shared = PlacePhotoCatalog()
    static let endpoint = URL(string: "https://stockmedia.nathanfennel.com/v1/catalog.json")!

    private static let catalogByteLimit = 8 * 1024 * 1024
    private static let thumbnailByteLimit = 2 * 1024 * 1024

    private struct Feed: Decodable {
        struct Photo: Decodable {
            struct Variant: Decodable {
                let url: URL
            }

            let placeKeys: [String]?
            let thumbnail: Variant
        }

        let schemaVersion: Int
        let photos: [Photo]
    }

    private final class RejectRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest
        ) async -> URLRequest? { nil }
    }

    private let session: URLSession
    private var index: [String: URL] = [:]
    private var refreshAfter = Date.distantPast
    private var pendingRefresh: Task<[String: URL]?, Never>?

    private init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = URLCache(memoryCapacity: 8 * 1024 * 1024, diskCapacity: 0)
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 12
        session = URLSession(configuration: configuration, delegate: RejectRedirects(), delegateQueue: nil)
    }

    static func networkKey(_ id: String) -> String { "cardoncue:\(id)" }
    static func albertHeijnKey(_ id: String) -> String { "albert-heijn:\(id)" }

    static func decode(_ data: Data) -> [String: URL]? {
        guard data.count <= catalogByteLimit,
              let feed = try? JSONDecoder().decode(Feed.self, from: data),
              feed.schemaVersion == 1 else { return nil }

        var index: [String: URL] = [:]
        for photo in feed.photos where isThumbnailURL(photo.thumbnail.url) {
            for key in photo.placeKeys ?? [] where key.hasPrefix("cardoncue:") || key.hasPrefix("albert-heijn:") {
                if index[key] == nil {
                    index[key] = photo.thumbnail.url
                }
            }
        }
        return index
    }

    func photoIndex() async -> [String: URL] {
        if Date() < refreshAfter { return index }
        if let pendingRefresh { return await pendingRefresh.value ?? index }

        let refresh = Task<[String: URL]?, Never> { [session] in
            guard let data = try? await Self.fetch(
                Self.endpoint,
                mimeType: "application/json",
                limit: Self.catalogByteLimit,
                cachePolicy: .reloadIgnoringLocalCacheData,
                session: session
            ) else { return nil }
            return Self.decode(data)
        }
        pendingRefresh = refresh
        let result = await refresh.value
        if let result { index = result }
        refreshAfter = Date().addingTimeInterval(result == nil ? 60 : 600)
        pendingRefresh = nil
        return index
    }

    func thumbnail(at url: URL) async -> CGImage? {
        guard Self.isThumbnailURL(url),
              let data = try? await Self.fetch(
                  url,
                  mimeType: "image/jpeg",
                  limit: Self.thumbnailByteLimit,
                  cachePolicy: .useProtocolCachePolicy,
                  session: session
              ),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }

        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 160
        ] as CFDictionary)
    }

    private static func isThumbnailURL(_ url: URL) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme == "https", components.host == endpoint.host,
              components.user == nil, components.password == nil, components.port == nil,
              components.query == nil, components.fragment == nil,
              components.percentEncodedPath.hasPrefix("/media/") else { return false }
        let filename = components.percentEncodedPath.dropFirst("/media/".count)
        return filename.hasSuffix(".jpg") && !filename.dropLast(4).isEmpty &&
            filename.utf8.allSatisfy {
                (48...57).contains($0) || (65...90).contains($0) ||
                (97...122).contains($0) || $0 == 45 || $0 == 46 || $0 == 95
            }
    }

    private static func fetch(
        _ url: URL,
        mimeType: String,
        limit: Int,
        cachePolicy: URLRequest.CachePolicy,
        session: URLSession
    ) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: cachePolicy)
        request.setValue(mimeType, forHTTPHeaderField: "Accept")
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.url == url, http.statusCode == 200,
              http.mimeType == mimeType, http.expectedContentLength <= Int64(limit) else {
            throw URLError(.badServerResponse)
        }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return data
    }
}
