import Foundation
import CoreLocation
import SwiftData
import UserNotifications
import Combine
import UIKit
import WatchConnectivity

/// Monitors nearby card locations and schedules one private reminder per visit.
@MainActor
final class GeofenceManager: NSObject, ObservableObject {
    static let shared = GeofenceManager()

    private let locationManager = CLLocationManager()
    private let notificationCenter = UNUserNotificationCenter.current()
    private let defaults = UserDefaults.standard
    private var modelContext: ModelContext?
    private let keychainService = KeychainService()

    @Published private(set) var authorizationStatus: CLAuthorizationStatus = .notDetermined
    @Published private(set) var hasPreciseLocation = false
    @Published private(set) var nearbyRemindersEnabled = UserDefaults.standard.bool(forKey: "CardOnCueNearbyRemindersEnabled")
    // The fixes used to select nearby stores stay private to the reminder service.
    var currentLocation: CLLocation? { nil }

    private static let regionPrefix = "cardoncue.nearby."
    private static let pinPrefix = regionPrefix + "pin."
    private static let storePrefix = regionPrefix + "ah."
    private static let legacyPrefix = "cardoncue.private-nearby."
    nonisolated static let notificationPrefix = "cardoncue.visit."
    private static let visitsKey = "CardOnCueNearbyVisits"

    private var targets: [String: CardGeofenceTarget] = [:]
    private var startingRegions: [String: CLCircularRegion] = [:]
    private var initialStates: [String: CLRegionState] = [:]
    private var visits: [String: NearbyReminderVisit] = [:]
    private var scheduling: Set<String> = []
    private var expiryTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    private var hasReconciled = false
    private var branchLocation: CLLocation?
    private var needsBranchLocation = false
    private var updatingBranchLocation = false
    private var watchesMovement = false

    private override init() {
        super.init()
        if let data = defaults.data(forKey: Self.visitsKey),
           let saved = try? JSONDecoder().decode([String: NearbyReminderVisit].self, from: data) {
            visits = saved
        }
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        authorizationStatus = locationManager.authorizationStatus
        hasPreciseLocation = locationManager.accuracyAuthorization == .fullAccuracy
        configureWatchConnectivity()
    }

    func configure(modelContext: ModelContext) {
        self.modelContext = modelContext
        refreshAfterReminderEdit()
        syncCardsToWatch()
    }

    /// Public entrypoint for UI flows to push the latest read-only card snapshot to watch.
    func syncCardsToWatch() {
        guard WCSession.isSupported() else { return }
        guard WCSession.default.activationState == .activated else { return }
        pushCardsToWatch()
    }

    func requestLocationPermission() {
        if authorizationStatus == .notDetermined {
            locationManager.requestWhenInUseAuthorization()
        }
    }

    func enableNearbyRemindersFromUserAction() {
        nearbyRemindersEnabled = true
        defaults.set(true, forKey: "CardOnCueNearbyRemindersEnabled")
        requestLocationPermission()
        Task {
            _ = try? await notificationCenter.requestAuthorization(options: [.alert, .sound])
            refreshAfterReminderEdit()
        }
    }

    func requestBackgroundReminderPermission() -> Bool {
        let key = "CardOnCueRequestedBackgroundReminders"
        guard nearbyRemindersEnabled, authorizationStatus == .authorizedWhenInUse,
              !defaults.bool(forKey: key) else { return false }
        defaults.set(true, forKey: key)
        locationManager.requestAlwaysAuthorization()
        return true
    }

    func disableNearbyReminders() {
        nearbyRemindersEnabled = false
        defaults.set(false, forKey: "CardOnCueNearbyRemindersEnabled")
        reconcileRegions(with: [:])
        updateBranchLocationDemand(false)
        refreshAfterReminderEdit()
    }

    func refreshAfterReminderEdit() {
        guard modelContext != nil else { return }
        refreshTask?.cancel()
        refreshTask = Task {
            let settings = await notificationCenter.notificationSettings()
            guard !Task.isCancelled else { return }
            reconcileReminders(notifications: settings.authorizationStatus)
            await removeOldNotifications()
        }
    }

    private func reconcileReminders(notifications: UNAuthorizationStatus) {
        let canLocate = authorizationStatus == .authorizedAlways || authorizationStatus == .authorizedWhenInUse
        let canNotify = notifications == .authorized || notifications == .provisional
        guard nearbyRemindersEnabled, canLocate, canNotify, hasPreciseLocation,
              CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else {
            updateBranchLocationDemand(false)
            reconcileRegions(with: [:])
            return
        }

        guard let cards = try? modelContext?.fetch(FetchDescriptor<CardModel>()) else { return }
        let eligible = cards.filter { $0.archivedAt == nil && $0.isValid && $0.isGeofenceEnabled }
            .sorted { $0.updatedAt == $1.updatedAt ? $0.id < $1.id : $0.updatedAt > $1.updatedAt }
        let bonusCard = eligible.first(where: AlbertHeijnDirectory.matchesCard)
        updateBranchLocationDemand(bonusCard != nil && !AlbertHeijnReminderStores.bundled.isEmpty)

        let cached = locationManager.location
        let distanceFrom = branchLocation ?? cached.flatMap { abs($0.timestamp.timeIntervalSinceNow) < 120 ? $0 : nil }
        let pins = eligible.compactMap(Self.pinnedTarget)
        let candidates = Self.nearbyTargets(pins: pins, bonusCardID: bonusCard?.id, around: distanceFrom,
                                           registered: Set(locationManager.monitoredRegions.map(\.identifier))
                                               .union(startingRegions.keys))
        reconcileRegions(with: candidates)
    }

    private static func pinnedTarget(for card: CardModel) -> CardGeofenceTarget? {
        guard card.metadata["reminderLocationSource"] == "userProvided",
              let latitude = Double(card.metadata["reminderLatitude"] ?? ""),
              let longitude = Double(card.metadata["reminderLongitude"] ?? ""),
              CLLocationCoordinate2DIsValid(.init(latitude: latitude, longitude: longitude)) else { return nil }
        return CardGeofenceTarget(cardId: card.id, locationId: "confirmedReminder", latitude: latitude,
                                 longitude: longitude, radius: max(50, min(1000, card.locationRadius)), name: "")
    }

    /// A foreground-only check for barcode presentation, independent of reminder preferences.
    func isAtCardLocation(_ card: CardModel) async -> Bool {
        guard hasPreciseLocation else { return false }
        var locations = card.geofenceTargets
        if let pin = Self.pinnedTarget(for: card) { locations.append(pin) }
        let includesAlbertHeijn = AlbertHeijnDirectory.matchesCard(card)
        guard !locations.isEmpty || includesAlbertHeijn,
              let location = await OneShotLocation().current(timeout: .seconds(3)) else { return false }
        return Self.isAtCardLocation(location, targets: locations, includesAlbertHeijn: includesAlbertHeijn)
    }

    static func isAtCardLocation(_ location: CLLocation, targets: [CardGeofenceTarget],
                                 includesAlbertHeijn: Bool, now: Date = .now) -> Bool {
        guard (0...15).contains(now.timeIntervalSince(location.timestamp)),
              location.horizontalAccuracy >= 0 else { return false }
        if targets.contains(where: { target in
            CLLocationCoordinate2DIsValid(.init(latitude: target.latitude, longitude: target.longitude))
                && target.radius.isFinite
                && distance(to: target, from: location) + location.horizontalAccuracy <= target.radius
        }) { return true }
        return includesAlbertHeijn && AlbertHeijnReminderStores.bundled.contains {
            location.distance(from: $0.location) + location.horizontalAccuracy <= 100
        }
    }

    static func nearbyTargets(pins: [CardGeofenceTarget], bonusCardID: String?, around location: CLLocation?,
                              registered: Set<String> = []) -> [String: CardGeofenceTarget] {
        var candidates = pins.map { (Self.pinPrefix + $0.cardId, $0) }
        if let bonusCardID {
            for store in AlbertHeijnReminderStores.bundled {
                let id = Self.storePrefix + store.id
                if let location {
                    // The region limit is shared with private pins. Avoid reserving slots for distant stores.
                    guard location.distance(from: store.location) <= 20_000 else { continue }
                } else if !registered.contains(id) {
                    continue
                }
                guard !pins.contains(where: { Self.distance(to: $0, from: store.location) < 100 }) else { continue }
                candidates.append((id, CardGeofenceTarget(cardId: bonusCardID, locationId: store.id,
                                                          latitude: store.latitude, longitude: store.longitude,
                                                          radius: 100, name: "")))
            }
        }
        if let location {
            let distances = Dictionary(uniqueKeysWithValues: candidates.map { id, target in
                (id, Self.distance(to: target, from: location))
            })
            candidates.sort { lhs, rhs in
                let lhsDistance = distances[lhs.0, default: .infinity]
                let rhsDistance = distances[rhs.0, default: .infinity]
                return lhsDistance == rhsDistance ? lhs.0 < rhs.0 : lhsDistance < rhsDistance
            }
        }
        var selected: [String: CardGeofenceTarget] = [:]
        for (id, target) in candidates {
            let point = CLLocation(latitude: target.latitude, longitude: target.longitude)
            guard !selected.values.contains(where: { Self.distance(to: $0, from: point) < 50 }) else { continue }
            selected[id] = target
            if selected.count == 20 { break }
        }
        return selected
    }

    private static func distance(to target: CardGeofenceTarget, from point: CLLocation) -> Double {
        point.distance(from: CLLocation(latitude: target.latitude, longitude: target.longitude))
    }

    private func updateBranchLocationDemand(_ needed: Bool) {
        needsBranchLocation = needed
        let canWatch = needed && authorizationStatus == .authorizedAlways
            && CLLocationManager.significantLocationChangeMonitoringAvailable()
        if canWatch != watchesMovement {
            watchesMovement = canWatch
            if canWatch { locationManager.startMonitoringSignificantLocationChanges() }
            else { locationManager.stopMonitoringSignificantLocationChanges() }
        }
        if !needed { branchLocation = nil }
        guard needed, !updatingBranchLocation, UIApplication.shared.applicationState == .active else { return }
        if let branchLocation, abs(branchLocation.timestamp.timeIntervalSinceNow) < 120 { return }
        updatingBranchLocation = true
        locationManager.requestLocation()
    }

    private func reconcileRegions(with wanted: [String: CardGeofenceTarget]) {
        let initial = !hasReconciled
        hasReconciled = true
        if initial {
            // Versions that monitored legacy card locations used "<card UUID>|<location ID>".
            for region in locationManager.monitoredRegions {
                let parts = region.identifier.split(separator: "|", maxSplits: 1)
                if parts.count == 2, UUID(uuidString: String(parts[0])) != nil {
                    locationManager.stopMonitoring(for: region)
                }
            }
        }
        let oldTargets = targets
        targets = wanted
        let registered = locationManager.monitoredRegions.union(startingRegions.values.map { $0 as CLRegion })
            .compactMap { $0 as? CLCircularRegion }
            .filter { $0.identifier.hasPrefix(Self.regionPrefix) }
        var retained: Set<String> = []
        for region in registered {
            if let target = wanted[region.identifier], Self.matches(region, target) {
                retained.insert(region.identifier)
                if initial { locationManager.requestState(for: region) }
            } else {
                startingRegions.removeValue(forKey: region.identifier)
                locationManager.stopMonitoring(for: region)
                endVisit(at: region.identifier)
            }
        }

        for (id, visit) in visits {
            if wanted[id]?.cardId != visit.cardID {
                endVisit(at: id)
            } else if oldTargets[id] == nil && !retained.contains(id) {
                endVisit(at: id)
            }
        }
        for (id, target) in wanted where !retained.contains(id) {
            let region = CLCircularRegion(center: .init(latitude: target.latitude, longitude: target.longitude),
                                          radius: target.radius, identifier: id)
            startingRegions[id] = region
            locationManager.startMonitoring(for: region)
        }

        let buffered = initialStates
        initialStates.removeAll()
        for (id, state) in buffered { updateVisit(at: id, state: state) }
        maintainVisits()
    }

    private static func matches(_ region: CLCircularRegion, _ target: CardGeofenceTarget) -> Bool {
        region.center.latitude == target.latitude && region.center.longitude == target.longitude && region.radius == target.radius
    }

    private func updateVisit(at id: String, state: CLRegionState) {
        guard id.hasPrefix(Self.regionPrefix), state != .unknown else { return }
        if !hasReconciled {
            initialStates[id] = state
            return
        }
        guard let target = targets[id], nearbyRemindersEnabled else { return }
        defer { maintainVisits() }
        switch state {
        case .inside:
            guard visits[id] == nil else { return }
            visits[id] = NearbyReminderVisit(cardID: target.cardId, arrival: Date(),
                                             delay: ReminderTiming.delay(in: defaults),
                                             duration: ReminderTiming.duration(in: defaults))
            saveVisits()
        case .outside:
            endVisit(at: id)
        default:
            break
        }
    }

    private func maintainVisits() {
        expiryTask?.cancel()
        let now = Date()
        var nextExpiry: Date?
        for (regionID, visit) in visits {
            if visit.expiresAt <= now {
                removeNotification(visit.notificationID)
            } else {
                nextExpiry = min(nextExpiry ?? visit.expiresAt, visit.expiresAt)
                if !visit.enqueued { enqueue(visit, at: regionID) }
            }
        }
        if let nextExpiry {
            expiryTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(max(0, nextExpiry.timeIntervalSinceNow)))
                guard !Task.isCancelled else { return }
                self?.maintainVisits()
            }
        }
    }

    private func enqueue(_ visit: NearbyReminderVisit, at regionID: String) {
        let id = visit.notificationID
        guard scheduling.insert(id).inserted else { return }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "CardOnCue reminder")
        content.body = String(localized: "A saved card may be useful nearby.")
        content.sound = .default
        content.userInfo = ["action": "openCard", "cardId": visit.cardID,
                            "expiresAt": visit.expiresAt.timeIntervalSince1970]
        // Let iOS deliver the delayed alert even if the application is suspended.
        let trigger = visit.deliveryAt > Date()
            ? UNTimeIntervalNotificationTrigger(timeInterval: max(1, visit.deliveryAt.timeIntervalSinceNow), repeats: false)
            : nil
        let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
        Task {
            defer { scheduling.remove(id) }
            guard visits[regionID]?.notificationID == id, visit.expiresAt > Date() else { return }
            do {
                try await notificationCenter.add(request)
                if visits[regionID]?.notificationID == id, visit.expiresAt > Date() {
                    visits[regionID]?.enqueued = true
                    saveVisits()
                } else {
                    removeNotification(id)
                }
            } catch {
                // Retry on the next location or foreground refresh.
            }
        }
    }

    private func endVisit(at regionID: String) {
        guard let visit = visits.removeValue(forKey: regionID) else { return }
        removeNotification(visit.notificationID)
        saveVisits()
    }

    private func saveVisits() {
        if visits.isEmpty { defaults.removeObject(forKey: Self.visitsKey) }
        else if let data = try? JSONEncoder().encode(visits) { defaults.set(data, forKey: Self.visitsKey) }
    }

    private func removeNotification(_ id: String) {
        notificationCenter.removePendingNotificationRequests(withIdentifiers: [id])
        notificationCenter.removeDeliveredNotifications(withIdentifiers: [id])
    }

    private func removeOldNotifications() async {
        let pending = await notificationCenter.pendingNotificationRequests()
        let delivered = await notificationCenter.deliveredNotifications()
        guard !Task.isCancelled else { return }
        let active = Set(visits.values.filter { $0.expiresAt > Date() }.map(\.notificationID))
        func obsolete(_ id: String) -> Bool {
            id.hasPrefix(Self.legacyPrefix) || (id.hasPrefix(Self.notificationPrefix) && !active.contains(id))
        }
        notificationCenter.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter(obsolete))
        notificationCenter.removeDeliveredNotifications(withIdentifiers: delivered.map(\.request.identifier).filter(obsolete))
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
            hasPreciseLocation = manager.accuracyAuthorization == .fullAccuracy
            refreshAfterReminderEdit()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor in
            updatingBranchLocation = false
            guard needsBranchLocation, (0...3_000).contains(location.horizontalAccuracy),
                  abs(location.timestamp.timeIntervalSinceNow) < 120 else { return }
            branchLocation = location
            refreshAfterReminderEdit()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in updatingBranchLocation = false }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didStartMonitoringFor region: CLRegion) {
        Task { @MainActor in
            guard let region = region as? CLCircularRegion, let target = targets[region.identifier],
                  Self.matches(region, target) else { return }
            startingRegions.removeValue(forKey: region.identifier)
            locationManager.requestState(for: region)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, monitoringDidFailFor region: CLRegion?, withError error: Error) {
        guard let id = region?.identifier else { return }
        Task { @MainActor in startingRegions.removeValue(forKey: id) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didDetermineState state: CLRegionState, for region: CLRegion) {
        Task { @MainActor in
            if hasReconciled {
                guard let region = region as? CLCircularRegion, let target = targets[region.identifier],
                      Self.matches(region, target) else { return }
            }
            updateVisit(at: region.identifier, state: state)
        }
    }
}

enum ReminderTiming {
    static let delays = [0, 15, 30, 60, 120, 300]
    static let durations = [60, 120, 300, 600, 900, 1800, 3600]
    static let delayKey = "CardOnCueReminderDelay"
    static let durationKey = "CardOnCueReminderDuration"
    static let defaultDelay = 0
    static let defaultDuration = 600

    static func delay(in defaults: UserDefaults) -> Int {
        let value = defaults.integer(forKey: delayKey)
        return delays.contains(value) ? value : defaultDelay
    }

    static func duration(in defaults: UserDefaults) -> Int {
        let value = defaults.integer(forKey: durationKey)
        return durations.contains(value) ? value : defaultDuration
    }
}

struct NearbyReminderVisit: Codable {
    let notificationID: String
    let cardID: String
    let deliveryAt: Date
    let expiresAt: Date
    var enqueued = false

    init(cardID: String, arrival: Date, delay: Int, duration: Int) {
        self.notificationID = GeofenceManager.notificationPrefix + UUID().uuidString
        self.cardID = cardID
        self.deliveryAt = arrival.addingTimeInterval(TimeInterval(delay))
        self.expiresAt = deliveryAt.addingTimeInterval(TimeInterval(duration))
    }
}

/// A public, offline OpenStreetMap extract, independent of the merchant directory.
enum AlbertHeijnReminderStores {
    struct Store: Decodable {
        let id: String
        let latitude: Double
        let longitude: Double

        var location: CLLocation { CLLocation(latitude: latitude, longitude: longitude) }
    }

    private struct Snapshot: Decodable {
        let stores: [Store]
    }

    static let attributionURL = URL(string: "https://www.openstreetmap.org/copyright")!
    static let bundled: [Store] = {
        guard let url = Bundle.main.url(forResource: "albert-heijn-reminder-stores", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) else { return [] }
        return snapshot.stores.filter {
            CLLocationCoordinate2DIsValid(.init(latitude: $0.latitude, longitude: $0.longitude))
        }
    }()
}
