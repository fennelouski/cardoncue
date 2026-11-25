import Foundation
import CoreLocation
import SwiftData
import UserNotifications
import Combine
import CryptoKit
import WatchConnectivity

/// Reconciles private pinned reminders with system-owned local location notifications.
@MainActor
final class GeofenceManager: NSObject, ObservableObject {
    static let shared = GeofenceManager()

    private let locationManager = CLLocationManager()
    private var modelContext: ModelContext?
    private let keychainService = KeychainService()

    @Published var authorizationStatus: CLAuthorizationStatus = .notDetermined
    @Published private(set) var nearbyRemindersEnabled = UserDefaults.standard.bool(forKey: "CardOnCueNearbyRemindersEnabled")
    private var reminderRevision = 0
    @Published var isMonitoring = false
    var currentLocation: CLLocation? { nil }

    // Constants
    private let maxGeofences = 20
    private let requestPrefix = "cardoncue.private-nearby."

    private override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        authorizationStatus = locationManager.authorizationStatus
        configureWatchConnectivity()
    }

    func configure(modelContext: ModelContext) {
        self.modelContext = modelContext
        if nearbyRemindersEnabled { startMonitoring() }
        else { stopMonitoring() }
        syncCardsToWatch()
    }

    /// Public entrypoint for UI flows to push the latest read-only card snapshot to watch.
    func syncCardsToWatch() {
        guard WCSession.isSupported() else { return }
        guard WCSession.default.activationState == .activated else { return }
        pushCardsToWatch()
    }

    // MARK: - Private, system-managed reminders

    func requestLocationPermission() {
        if authorizationStatus == .notDetermined {
            locationManager.requestWhenInUseAuthorization()
        }
    }

    func enableNearbyRemindersFromUserAction() {
        nearbyRemindersEnabled = true
        UserDefaults.standard.set(true, forKey: "CardOnCueNearbyRemindersEnabled")
        requestLocationPermission()
        let center = UNUserNotificationCenter.current()
        Task { @MainActor in
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            refreshAfterReminderEdit()
        }
    }

    func disableNearbyReminders() {
        nearbyRemindersEnabled = false
        UserDefaults.standard.set(false, forKey: "CardOnCueNearbyRemindersEnabled")
        stopMonitoring()
    }

    func refreshAfterReminderEdit() {
        reminderRevision += 1
        let revision = reminderRevision
        Task { @MainActor in await reconcileReminders(revision: revision) }
    }

    func startMonitoring() {
        // The OS monitors UNLocationNotificationTrigger requests. The app never
        // starts periodic location updates or asks for Always authorization.
        refreshAfterReminderEdit()
    }

    func stopMonitoring() {
        isMonitoring = false
        // Retire any regions registered by older debug or application versions.
        for region in locationManager.monitoredRegions {
            locationManager.stopMonitoring(for: region)
        }
        refreshAfterReminderEdit()
    }

    private func reconcileReminders(revision: Int) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let settings = await center.notificationSettings()
        guard revision == reminderRevision else { return }

        let registered = pending.filter { $0.identifier.hasPrefix(requestPrefix) }
        let authorized = authorizationStatus == .authorizedAlways || authorizationStatus == .authorizedWhenInUse
        let notificationsAllowed = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
        guard nearbyRemindersEnabled, authorized, notificationsAllowed, let modelContext else {
            center.removePendingNotificationRequests(withIdentifiers: registered.map(\.identifier))
            let delivered = await center.deliveredNotifications()
            if revision == reminderRevision {
                center.removeDeliveredNotifications(withIdentifiers: delivered.map(\.request.identifier).filter { $0.hasPrefix(requestPrefix) })
                isMonitoring = false
            }
            return
        }

        guard let cards = try? modelContext.fetch(FetchDescriptor<CardModel>()) else { return }
        // Pin edits are explicit. Keep nearby pins separate from legacy maps or places.
        let eligible = cards.compactMap { card -> CardGeofenceTarget? in
            guard card.archivedAt == nil, card.isValid, card.isGeofenceEnabled,
                  card.metadata["reminderLocationSource"] == "userProvided",
                  let lat = Double(card.metadata["reminderLatitude"] ?? ""),
                  let lon = Double(card.metadata["reminderLongitude"] ?? ""),
                  CLLocationCoordinate2DIsValid(CLLocationCoordinate2D(latitude: lat, longitude: lon))
            else { return nil }
            return CardGeofenceTarget(cardId: card.id, locationId: "confirmedReminder",
                                      latitude: lat, longitude: lon, radius: max(50, min(1000, card.locationRadius)),
                                      name: "")
        }.sorted { $0.cardId < $1.cardId }
        var wanted: [CardGeofenceTarget] = []
        for target in eligible {
            guard wanted.count < maxGeofences else { break }
            let location = CLLocation(latitude: target.latitude, longitude: target.longitude)
            // Two cards confirmed at the same branch get a single generic reminder.
            guard !wanted.contains(where: {
                location.distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude)) < 50
            }) else { continue }
            wanted.append(target)
        }

        let wantedIDs = Set(wanted.map { requestPrefix + $0.cardId })
        center.removePendingNotificationRequests(withIdentifiers: registered.map(\.identifier).filter { !wantedIDs.contains($0) })
        let byID = Dictionary(uniqueKeysWithValues: registered.map { ($0.identifier, $0) })
        var scheduled = false
        for target in wanted {
            guard revision == reminderRevision else { return }
            let identifier = requestPrefix + target.cardId
            let coord = CLLocationCoordinate2D(latitude: target.latitude, longitude: target.longitude)
            if let previous = byID[identifier]?.trigger as? UNLocationNotificationTrigger,
               let old = previous.region as? CLCircularRegion, old.center.latitude == coord.latitude,
               old.center.longitude == coord.longitude, old.radius == target.radius {
                scheduled = true
                continue
            }
            let region = CLCircularRegion(center: coord, radius: target.radius, identifier: identifier)
            region.notifyOnEntry = true
            region.notifyOnExit = false
            let content = UNMutableNotificationContent()
            content.title = String(localized: "CardOnCue reminder")
            content.body = String(localized: "A saved card may be useful nearby.")
            content.sound = .default
            content.userInfo = ["action": "openCard", "cardId": target.cardId]
            let request = UNNotificationRequest(identifier: identifier, content: content,
                                                trigger: UNLocationNotificationTrigger(region: region, repeats: true))
            do {
                try await center.add(request)
                if revision == reminderRevision { scheduled = true }
                else {
                    // A permission/toggle edit overtook this asynchronous registration.
                    center.removePendingNotificationRequests(withIdentifiers: [identifier])
                    refreshAfterReminderEdit()
                    return
                }
            } catch {
                // Never block card access if a device denies location or caps its requests.
            }
        }
        if revision == reminderRevision { isMonitoring = scheduled }
    }

    private func configureWatchConnectivity() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    private func pushCardsToWatch() {
        guard let modelContext else { return }

        do {
            let descriptor = FetchDescriptor<CardModel>(
                predicate: #Predicate { card in
                    card.archivedAt == nil
                },
                sortBy: [SortDescriptor(\CardModel.updatedAt, order: .reverse)]
            )
            let cards = try modelContext.fetch(descriptor)
            let syncedCards = try cards.compactMap { card -> WatchSyncCardDTO? in
                guard let masterKey = try keychainService.getMasterKey() else { return nil }
                let payload = try card.decryptPayload(masterKey: masterKey)
                return WatchSyncCardDTO(
                    id: card.id,
                    cardName: card.name,
                    barcodeType: card.barcodeType.rawValue,
                    payload: payload,
                    locationName: card.locationName,
                    availableCardsCount: cards.count
                )
            }

            let snapshot = WatchSyncSnapshotDTO(cards: syncedCards, syncedAt: Date().timeIntervalSince1970)
            let payloadData = try JSONEncoder().encode(snapshot)
            let appContext: [String: Any] = [
                "cardsPayload": payloadData
            ]
            try WCSession.default.updateApplicationContext(appContext)
            print("✅ Synced \(syncedCards.count) cards to watch")
        } catch {
            print("⚠️ Failed to sync cards to watch: \(error.localizedDescription)")
        }
    }

    // MARK: - Helper Methods

    func getCard(for identifier: String) -> CardModel? {
        guard let modelContext = modelContext else { return nil }

        do {
            let descriptor = FetchDescriptor<CardModel>(
                predicate: #Predicate { card in
                    card.id == identifier
                }
            )
            return try modelContext.fetch(descriptor).first
        } catch {
            print("❌ Failed to fetch card: \(error)")
            return nil
        }
    }
}

extension GeofenceManager: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        if let error {
            print("⚠️ WCSession activation failed: \(error.localizedDescription)")
            return
        }

        guard activationState == .activated else { return }
        Task { @MainActor in
            self.pushCardsToWatch()
        }
    }

    #if os(iOS)
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
    #endif
}

private struct WatchSyncSnapshotDTO: Codable {
    let cards: [WatchSyncCardDTO]
    let syncedAt: TimeInterval
}

private struct WatchSyncCardDTO: Codable {
    let id: String
    let cardName: String
    let barcodeType: String
    let payload: String
    let locationName: String?
    let availableCardsCount: Int
}

// MARK: - CLLocationManagerDelegate

extension GeofenceManager: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            authorizationStatus = manager.authorizationStatus
            refreshAfterReminderEdit()
        }
    }
}
