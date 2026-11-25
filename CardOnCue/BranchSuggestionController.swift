import Combine
import CoreLocation
import Foundation

/// One foreground location attempt per eligible local session; no background manager,
/// location history, network calls, or shared directory writes.
@MainActor
final class BranchSuggestionController: NSObject, ObservableObject {
    static let shared = BranchSuggestionController()

    struct Suggestion: Identifiable {
        let id = UUID()
        let cardID: String
        let candidate: BranchPresentationSession.Candidate
    }

    @Published private(set) var enabled = UserDefaults.standard.bool(forKey: "BranchSuggestionsEnabled")
    @Published private(set) var suggestion: Suggestion?

    private let location = CLLocationManager()
    private var session = BranchPresentationSession()
    private var firstCardID: String?
    private var activeCardID: String?
    private var foreground = false
    private var browsing = false
    private var requestedPin = false
    private var qualification: Task<Void, Never>?
    private var expiry: Task<Void, Never>?
    private let defaults = UserDefaults.standard

    private override init() {
        super.init()
        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
    }

    func setEnabled(_ value: Bool) {
        enabled = value
        defaults.set(value, forKey: "BranchSuggestionsEnabled")
        if !value {
            resetSession()
            clearSuggestion()
        }
        if value && location.authorizationStatus == .notDetermined {
            // Only reached by the dedicated, opt-in Settings control.
            location.requestWhenInUseAuthorization()
        }
    }

    func setForeground(_ value: Bool) {
        foreground = value
        if !value { resetSession() }
    }

    func setBrowsing(_ value: Bool) {
        browsing = value
        if value { settleAfterQuietInterval() }
    }

    func begin(cardID: String, merchant: String) {
        guard enabled, foreground, suggestion == nil, !merchant.isEmpty,
              defaults.double(forKey: "BranchSuggestionsNextOffer") <= Date().timeIntervalSince1970,
              activeCardID == nil else { return }
        qualification?.cancel()
        activeCardID = cardID
        if firstCardID == nil { firstCardID = cardID }
        session.begin(cardID: cardID, merchant: merchant, at: Date())
        let status = location.authorizationStatus
        if !requestedPin, status == .authorizedWhenInUse || status == .authorizedAlways {
            requestedPin = true
            location.requestLocation()
        }
    }

    func end(cardID: String) {
        guard activeCardID == cardID else { return }
        activeCardID = nil
        session.end(cardID: cardID, at: Date())
        location.stopUpdatingLocation()
        settleAfterQuietInterval()
    }

    func snooze() {
        defaults.set(Date().addingTimeInterval(4 * 3600).timeIntervalSince1970, forKey: "BranchSuggestionsNextOffer")
        clearSuggestion()
    }

    func dismiss() {
        defaults.set(Date().addingTimeInterval(24 * 3600).timeIntervalSince1970, forKey: "BranchSuggestionsNextOffer")
        clearSuggestion()
    }

    private func clearSuggestion() {
        expiry?.cancel()
        suggestion = nil
    }

    private func settleAfterQuietInterval() {
        guard enabled, foreground, browsing, activeCardID == nil, let firstCardID else { return }
        qualification?.cancel()
        qualification = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(31))
            guard !Task.isCancelled, let self, self.enabled, self.foreground, self.browsing, self.activeCardID == nil else { return }
            if let candidate = self.session.candidate(now: Date(), isOrdinaryForegroundBrowsing: true) {
                self.suggestion = Suggestion(cardID: firstCardID, candidate: candidate)
                self.defaults.set(Date().addingTimeInterval(24 * 3600).timeIntervalSince1970, forKey: "BranchSuggestionsNextOffer")
                self.expiry = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(24 * 3600))
                    if !Task.isCancelled { self?.clearSuggestion() }
                }
            }
            self.resetSession()
        }
    }

    private func resetSession() {
        qualification?.cancel()
        qualification = nil
        session.invalidate()
        session = BranchPresentationSession()
        firstCardID = nil
        activeCardID = nil
        requestedPin = false
        location.stopUpdatingLocation()
    }
}

extension BranchSuggestionController: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let point = locations.last else { return }
        let pin = BranchPresentationSession.Pin(latitude: point.coordinate.latitude,
                                                longitude: point.coordinate.longitude,
                                                accuracy: point.horizontalAccuracy,
                                                capturedAt: point.timestamp)
        Task { @MainActor in
            guard self.foreground, self.enabled, self.activeCardID != nil else { return }
            self.session.receiveForegroundPin(pin, receivedAt: Date())
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Offline, denied, or inaccurate measurements never interrupt card display.
    }
}
