import Foundation
import CryptoKit

// MARK: - Card Template Matching

struct CardTemplateMatchRequest: Codable {
    let imageHash: String
    let textSignature: String?
    let limit: Int
}

struct CardTemplateMatchResponse: Codable {
    let matches: [CardTemplate]
    let count: Int

    struct CardTemplate: Codable {
        let id: String
        let imageHash: String
        let textSignature: String?
        let cardName: String
        let cardType: String?
        let locationName: String?
        let locationAddress: String?
        let locationLat: Double?
        let locationLng: Double?
        let confidenceScore: Double
        let usageCount: Int
        let verified: Bool
        let designVariant: String?
    }
}

// MARK: - Gift Card Brand Discovery

struct GiftCardDiscoveryRequest: Codable {
    let cardName: String
    let barcode: String?
    let metadata: [String: String]?
}

struct GiftCardBrandResponse: Codable {
    let ok: Bool
    let brand: GiftCardBrand
    let acceptedNetworks: [AcceptedNetwork]

    struct GiftCardBrand: Codable {
        let id: String
        let name: String
        let issuer: String
        let description: String
        let acceptedNetworkIds: [String]
        let category: String
        let autoDiscovered: Bool
    }

    struct AcceptedNetwork: Codable {
        let networkId: String
        let networkName: String
    }
}

struct BrandResolveResponse: Codable {
    let ok: Bool
    let brand: ResolvedBrand

    struct ResolvedBrand: Codable {
        let name: String
        let displayName: String
        let category: String?
        let domain: String
        let logoUrl: String?
        let source: String
        let tier: Int
        let verified: Bool
    }
}

// MARK: - Network Locations

struct NetworkLocationsResponse: Codable {
    let network: Network
    let locations: [NetworkLocation]

    struct Network: Codable {
        let id: String
        let name: String
    }

    struct NetworkLocation: Codable {
        let id: String
        let name: String
        let lat: Double
        let lon: Double
        let radiusMeters: Double
        let notes: String?
    }
}

/// HTTP client for CardOnCue API
class APIClient {
    private let baseURL: URL
    private let keychainService: KeychainService
    private let session: URLSession

    enum APIError: LocalizedError {
        case invalidURL
        case noData
        case decodingFailed
        case unauthorized
        case serverError(Int)
        case networkError(Error)

        var errorDescription: String? {
            switch self {
            case .invalidURL:
                return "Invalid API URL"
            case .noData:
                return "No data received from server"
            case .decodingFailed:
                return "Failed to decode server response"
            case .unauthorized:
                return "Unauthorized. Please sign in again."
            case .serverError(let code):
                return "Server error (HTTP \(code))"
            case .networkError(let error):
                return "Network error: \(error.localizedDescription)"
            }
        }
    }

    /// Production base URL, used as a safe fallback for an invalid override.
    static let defaultBaseURL = "https://cardoncue.nathanfennel.com/api"

    init(baseURL: String, keychainService: KeychainService) {
        // Never crash on a malformed base URL; fall back to the known-good default.
        self.baseURL = URL(string: baseURL) ?? URL(string: APIClient.defaultBaseURL)!
        self.keychainService = keychainService
        self.session = URLSession.shared
    }

    // MARK: - Authentication

    func signInWithApple(identityToken: String, userIdentifier: String, email: String?, fullName: PersonNameComponents?) async throws -> AuthResponse {
        let endpoint = "/auth/apple"

        let body: [String: Any] = [
            "identity_token": identityToken,
            "user_identifier": userIdentifier,
            "email": email as Any,
            "full_name": fullName.map { ["given_name": $0.givenName, "family_name": $0.familyName] } as Any
        ]

        let response: AuthResponse = try await post(endpoint, body: body, authenticated: false)

        // Store tokens in Keychain
        try keychainService.storeAccessToken(response.accessToken)
        try keychainService.storeRefreshToken(response.refreshToken)

        return response
    }

    // MARK: - Cards

    func getCards() async throws -> [Card] {
        let endpoint = "/v1/cards"
        let response: CardsResponse = try await get(endpoint)
        return response.cards
    }

    func createCard(_ card: EncryptedCard) async throws -> Card {
        let endpoint = "/v1/cards"

        // Create request body from EncryptedCard
        let request = CardCreateRequest(
            name: card.name,
            barcodeType: card.barcodeType,
            payloadEncrypted: card.payloadEncrypted,
            tags: card.tags,
            networkIds: card.networkIds,
            validFrom: card.validFrom,
            validTo: card.validTo,
            oneTime: card.oneTime,
            metadata: card.metadata
        )

        // Send request and get encrypted response
        let response: CardResponse = try await post(endpoint, body: request)

        // Get master key for decryption
        guard let masterKey = try keychainService.getMasterKey() else {
            throw APIError.unauthorized
        }

        // Parse encrypted payload (format: "nonce:ciphertext:tag")
        guard let (nonce, ciphertext, tag) = EncryptedCard.parsePayloadEncrypted(response.payloadEncrypted) else {
            throw APIError.decodingFailed
        }

        // Decrypt payload
        let sealedBox = try AES.GCM.SealedBox(
            nonce: try AES.GCM.Nonce(data: nonce),
            ciphertext: ciphertext,
            tag: tag
        )
        let decrypted = try AES.GCM.open(sealedBox, using: masterKey)

        guard let payload = String(data: decrypted, encoding: .utf8) else {
            throw APIError.decodingFailed
        }

        // Create Card from response with decrypted payload
        return Card(
            id: response.id,
            userId: response.userId,
            name: response.name,
            barcodeType: response.barcodeType,
            payload: payload,
            tags: response.tags,
            networkIds: response.networkIds,
            validFrom: response.validFrom,
            validTo: response.validTo,
            oneTime: response.oneTime,
            usedAt: response.usedAt,
            metadata: response.metadata,
            createdAt: response.createdAt,
            updatedAt: response.updatedAt,
            archivedAt: response.archivedAt
        )
    }

    // MARK: - Card Template Matching

    func matchCardTemplate(imageHash: String, textSignature: String?, limit: Int = 5) async throws -> CardTemplateMatchResponse {
        let endpoint = "/v1/card-templates/match"
        let request = CardTemplateMatchRequest(
            imageHash: imageHash,
            textSignature: textSignature,
            limit: limit
        )
        return try await post(endpoint, body: request)
    }

    // MARK: - Brand Discovery

    func discoverGiftCardBrand(cardName: String, barcode: String?, metadata: [String: String]?) async throws -> GiftCardBrandResponse {
        let endpoint = "/v1/gift-cards/discover-brand"
        let request = GiftCardDiscoveryRequest(
            cardName: cardName,
            barcode: barcode,
            metadata: metadata
        )
        return try await post(endpoint, body: request)
    }

    // MARK: - Network Locations

    func getNetworkLocations(networkId: String, near: (lat: Double, lon: Double)?, limit: Int = 50) async throws -> NetworkLocationsResponse {
        var endpoint = "/v1/networks/\(networkId)/locations?limit=\(limit)"
        if let near = near {
            endpoint += "&near=\(near.lat),\(near.lon)"
        }
        return try await get(endpoint)
    }

    // MARK: - Card sync (Postgres row for location submissions)

    @discardableResult
    func syncCard(_ card: EncryptedCard) async throws -> String {
        let endpoint = "/v1/cards/sync"
        let request = CardSyncRequest(
            id: card.id,
            name: card.name,
            barcodeType: card.barcodeType,
            payloadEncrypted: card.payloadEncrypted,
            tags: card.tags,
            networkIds: card.networkIds,
            metadata: card.metadata
        )
        let response: CardSyncResponse = try await post(endpoint, body: request)
        return response.card.id
    }

    // MARK: - Location submissions

    func reportCardLocation(
        cardId: String,
        locationName: String,
        address: String?,
        latitude: Double?,
        longitude: Double?,
        notes: String?,
        source: String = "add_place"
    ) async throws -> ReportCardLocationResponse {
        let endpoint = "/v1/cards/\(cardId)/locations"
        let request = ReportCardLocationRequest(
            locationName: locationName,
            address: address,
            latitude: latitude,
            longitude: longitude,
            notes: notes,
            source: source
        )
        return try await post(endpoint, body: request)
    }

    // MARK: - Scan feedback

    /// Records whether an in-app barcode scanned. Best-effort and unauthenticated
    /// so it works even when the user isn't signed in. Call twice with the same
    /// `submissionId` (thumb tap, then note) — the server upserts into one row.
    @discardableResult
    func submitScanFeedback(
        submissionId: String,
        deviceId: String,
        cardId: String,
        barcodeType: String,
        worked: Bool,
        note: String?
    ) async throws -> ScanFeedbackResponse {
        let request = ScanFeedbackRequest(
            submissionId: submissionId,
            deviceId: deviceId,
            cardId: cardId,
            barcodeType: barcodeType,
            worked: worked,
            note: note
        )
        return try await post("/v1/scan-feedback", body: request, authenticated: false)
    }

    // MARK: - Brand Icon Resolution

    func resolveBrand(name: String, locationName: String? = nil, website: String? = nil) async throws -> BrandResolveResponse {
        var endpoint = "/v1/brands/resolve?name=\(name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? name)"
        if let locationName, !locationName.isEmpty,
           let encoded = locationName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            endpoint += "&locationName=\(encoded)"
        }
        if let website, !website.isEmpty,
           let encoded = website.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            endpoint += "&website=\(encoded)"
        }
        return try await get(endpoint, authenticated: false)
    }

    // MARK: - Generic HTTP Methods

    /// Build a URL preserving any query string in endpoint (appendingPathComponent percent-encodes "?").
    private func buildURL(for endpoint: String) -> URL? {
        let base = baseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let path = endpoint.hasPrefix("/") ? endpoint : "/" + endpoint
        return URL(string: base + path)
    }

    private func get<T: Decodable>(_ endpoint: String, authenticated: Bool = true) async throws -> T {
        guard let url = buildURL(for: endpoint) else { throw APIError.invalidURL }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"

        if authenticated {
            try addAuthHeader(to: &request)
        }

        return try await performRequest(request)
    }

    private func post<T: Decodable, U: Encodable>(_ endpoint: String, body: U, authenticated: Bool = true) async throws -> T {
        guard let url = buildURL(for: endpoint) else { throw APIError.invalidURL }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        // Encode body
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        request.httpBody = try encoder.encode(body)

        if authenticated {
            try addAuthHeader(to: &request)
        }

        return try await performRequest(request)
    }

    private func post<T: Decodable>(_ endpoint: String, body: [String: Any], authenticated: Bool = true) async throws -> T {
        guard let url = buildURL(for: endpoint) else { throw APIError.invalidURL }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        // Encode body
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        if authenticated {
            try addAuthHeader(to: &request)
        }

        return try await performRequest(request)
    }

    private func performRequest<T: Decodable>(_ request: URLRequest) async throws -> T {
        do {
            let (data, response) = try await session.data(for: request)

            guard let httpResponse = response as? HTTPURLResponse else {
                throw APIError.networkError(NSError(domain: "Invalid response", code: -1))
            }

            // Handle HTTP errors
            switch httpResponse.statusCode {
            case 200...299:
                break
            case 401:
                throw APIError.unauthorized
            default:
                throw APIError.serverError(httpResponse.statusCode)
            }

            // Decode response
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            decoder.dateDecodingStrategy = .iso8601

            do {
                return try decoder.decode(T.self, from: data)
            } catch {
                // Never log the raw response body: for auth endpoints it contains access/refresh
                // tokens, and for card endpoints it may contain encrypted card blobs.
                #if DEBUG
                print("❌ Decoding error for \(T.self): \(error)")
                #endif
                throw APIError.decodingFailed
            }

        } catch let error as APIError {
            throw error
        } catch {
            throw APIError.networkError(error)
        }
    }

    private func addAuthHeader(to request: inout URLRequest) throws {
        guard let token = try keychainService.getAccessToken() else {
            throw APIError.unauthorized
        }
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    }
}

// MARK: - Response Models

struct AuthResponse: Codable {
    let accessToken: String
    let refreshToken: String
    let expiresIn: Int
    let tokenType: String
    let user: User

    struct User: Codable {
        let id: String
        let email: String?
        let fullName: String?
        let createdAt: Date
        let preferences: Preferences

        struct Preferences: Codable {
            let syncEnabled: Bool
            let notificationRadiusMeters: Int
        }
    }
}

struct CardsResponse: Codable {
    let cards: [Card]
    let count: Int
}

struct CardCreateRequest: Codable {
    let name: String
    let barcodeType: BarcodeType
    let payloadEncrypted: String
    let tags: [String]
    let networkIds: [String]
    let validFrom: Date?
    let validTo: Date?
    let oneTime: Bool
    let metadata: [String: String]
}

struct CardSyncRequest: Codable {
    let id: String
    let name: String
    let barcodeType: BarcodeType
    let payloadEncrypted: String
    let tags: [String]
    let networkIds: [String]
    let metadata: [String: String]
}

struct CardSyncResponse: Codable {
    let success: Bool
    let card: SyncedCardRef

    struct SyncedCardRef: Codable {
        let id: String
    }
}

struct ScanFeedbackRequest: Codable {
    let submissionId: String
    let deviceId: String
    let cardId: String
    let barcodeType: String
    let worked: Bool
    let note: String?
}

struct ScanFeedbackResponse: Codable {
    let success: Bool
}

struct ReportCardLocationRequest: Codable {
    let locationName: String
    let address: String?
    let latitude: Double?
    let longitude: Double?
    let notes: String?
    let source: String
}

struct ReportCardLocationResponse: Codable {
    let success: Bool
    let duplicate: Bool?
    let location: ReportedLocation?

    struct ReportedLocation: Codable {
        let id: String
        let locationName: String
        let status: String?
        let reportCount: Int?
    }
}

private struct CardResponse: Codable {
    let id: String
    let userId: String
    let name: String
    let barcodeType: BarcodeType
    let payloadEncrypted: String
    let tags: [String]
    let networkIds: [String]
    let validFrom: Date?
    let validTo: Date?
    let oneTime: Bool
    let usedAt: Date?
    let metadata: [String: String]
    let createdAt: Date
    let updatedAt: Date
    let archivedAt: Date?
}
