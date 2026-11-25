import Foundation

/// Local, value-type qualification. Viewing a barcode never proves it was scanned.
struct BranchPresentationSession {
    struct Pin: Codable, Equatable {
        var latitude: Double
        var longitude: Double
        var accuracy: Double
        var capturedAt: Date

        var valid: Bool {
            latitude.isFinite && longitude.isFinite && (-90...90).contains(latitude) &&
                (-180...180).contains(longitude) && (0 ... 35).contains(accuracy)
        }
    }

    struct Candidate: Codable, Equatable {
        let merchant: String
        let pin: Pin
        let createdAt: Date
        let expiresAt: Date
    }

    private var firstPresentation: Date?
    private var currentPresentation: (id: String, start: Date)?
    private var distinctCards: Set<String> = []
    private var presentedSeconds: TimeInterval = 0
    private var lastExit: Date?
    private var merchant: String?
    private var pin: Pin?
    private var invalidated = false

    mutating func begin(cardID: String, merchant: String, at time: Date) {
        guard currentPresentation == nil else { return }
        if firstPresentation == nil {
            firstPresentation = time
            self.merchant = merchant
        }
        distinctCards.insert(cardID)
        currentPresentation = (cardID, time)
    }

    mutating func receiveForegroundPin(_ point: Pin, receivedAt: Date) {
        guard !invalidated, pin == nil, let currentPresentation,
              point.capturedAt >= currentPresentation.start,
              (0...15).contains(receivedAt.timeIntervalSince(point.capturedAt)),
              point.valid else { return }
        pin = point
    }

    mutating func end(cardID: String, at time: Date) {
        guard let current = currentPresentation, current.id == cardID else { return }
        presentedSeconds += max(0, time.timeIntervalSince(current.start))
        currentPresentation = nil
        lastExit = time
    }

    mutating func invalidate() {
        invalidated = true
        pin = nil
    }

    func candidate(now: Date, isOrdinaryForegroundBrowsing: Bool) -> Candidate? {
        guard !invalidated, isOrdinaryForegroundBrowsing, currentPresentation == nil,
              distinctCards.count == 1, (2...45).contains(presentedSeconds),
              let merchant, !merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let firstPresentation, let lastExit, let pin,
              (0...90).contains(lastExit.timeIntervalSince(firstPresentation)),
              (30...300).contains(now.timeIntervalSince(lastExit)) else { return nil }
        return Candidate(merchant: merchant, pin: pin, createdAt: now,
                         expiresAt: now.addingTimeInterval(24 * 60 * 60))
    }

    /// Schema for a future, independently authorized contribution. Does not implicitly
    /// transmit, does not include any card data, and is not a verified directory record.
    struct UnverifiedContribution: Codable, Equatable {
        let merchant: String
        let latitude: Double
        let longitude: Double

        init?(confirmedMerchant: String, confirmedLatitude: Double, confirmedLongitude: Double, explicitConsent: Bool) {
            let merchant = confirmedMerchant.trimmingCharacters(in: .whitespacesAndNewlines)
            guard explicitConsent, !merchant.isEmpty, merchant.count <= 120,
                  confirmedLatitude.isFinite, confirmedLongitude.isFinite,
                  (-90...90).contains(confirmedLatitude), (-180...180).contains(confirmedLongitude) else { return nil }
            self.merchant = merchant
            latitude = confirmedLatitude
            longitude = confirmedLongitude
        }
    }
}
