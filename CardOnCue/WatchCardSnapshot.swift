import Foundation

struct WatchCardDisplay: Codable, Identifiable {
    let id: String
    let cardName: String
    let barcodeType: String
    let payload: String
    let locationName: String?
    let availableCardsCount: Int
}

/// A payload edit that keeps the same card ID must replace the rendered image.
/// Compare exact bytes even when Swift considers two Unicode strings equivalent.
struct WatchRenderKey: Equatable {
    let bytes: Data
    let format: String

    init(payload: String, format: String) {
        bytes = Data(payload.utf8)
        self.format = format
    }
}

/// Shared wire format, including the original phone's timestamp and field names.
struct WatchCardSnapshot: Codable {
    let cards: [WatchCardDisplay]
    let syncedAt: TimeInterval

    func validate() throws {
        guard syncedAt.isFinite, Set(cards.map(\.id)).count == cards.count,
              cards.allSatisfy({ !$0.id.isEmpty && !$0.payload.isEmpty && BarcodeType(rawValue: $0.barcodeType) != nil
                  && $0.availableCardsCount == cards.count })
        else { throw CocoaError(.fileReadCorruptFile) }
    }

    #if !os(watchOS)
    @MainActor
    static func encode(_ library: [CardModel], keys: KeychainService) throws -> Data {
        let active = library.filter { $0.archivedAt == nil }
        // A real empty wallet clears the Watch even if a key is temporarily
        // inaccessible. Never emit a partial wallet if any card fails.
        let key = active.isEmpty ? nil : try keys.getMasterKey()
        let cards = try active.map { card -> WatchCardDisplay in
            guard let key else { throw KeychainService.KeychainError.itemNotFound }
            guard let type = BarcodeType(rawValue: card.barcodeTypeRaw) else { throw CocoaError(.fileReadCorruptFile) }
            return WatchCardDisplay(id: card.id, cardName: card.name, barcodeType: type.rawValue,
                                    payload: try card.decryptPayload(masterKey: key),
                                    locationName: card.locationName, availableCardsCount: active.count)
        }
        let snapshot = Self(cards: cards, syncedAt: Date().timeIntervalSince1970)
        try snapshot.validate()
        return try JSONEncoder().encode(snapshot)
    }
    #endif
}

/// Only a complete phone snapshot can supply a barcode. Taps select by ID.
struct WatchWallet {
    private(set) var cards: [WatchCardDisplay] = []
    private(set) var selection: String?
    private(set) var received = false
    private static let selectionKey = "watchSelectedCardID.v1"

    init(defaults: UserDefaults) {
        // Never trust legacy barcode caches, which could contain archived cards.
        defaults.removeObject(forKey: "watchLastDisplayedCard")
        defaults.removeObject(forKey: "watchSyncedCards")
        selection = defaults.string(forKey: Self.selectionKey)
    }

    mutating func receive(_ data: Data, defaults: UserDefaults) throws {
        let latest = try JSONDecoder().decode(WatchCardSnapshot.self, from: data)
        try latest.validate()
        cards = latest.cards
        received = true
        if !cards.contains(where: { $0.id == selection }) {
            selection = cards.first?.id
            defaults.set(selection, forKey: Self.selectionKey)
        }
    }

    mutating func select(_ id: String, defaults: UserDefaults) {
        guard cards.contains(where: { $0.id == id }) else { return }
        selection = id
        defaults.set(id, forKey: Self.selectionKey)
    }

    func reminder(_ info: [AnyHashable: Any], now: TimeInterval) -> String? {
        guard let action = info["action"] as? String,
              action == "openCard" || action == "startLiveActivity",
              let id = info["cardId"] as? String, cards.contains(where: { $0.id == id }) else { return nil }
        if action == "openCard" || info["expiresAt"] != nil {
            guard let expiry = info["expiresAt"] as? TimeInterval,
                  expiry.isFinite, expiry > now else { return nil }
        }
        return id
    }
}
