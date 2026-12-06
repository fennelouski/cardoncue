import CoreLocation
import CryptoKit
import SwiftData
import SwiftUI
import UIKit

struct SharedCardReviewView: View {
    let draft: SharedCardInbox.Draft
    let didFinish: () -> Void
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var reminders: GeofenceManager
    @State private var image: UIImage?
    @State private var name = ""
    @State private var code = ""
    @State private var memberID = ""
    @State private var type: BarcodeType = .qr
    @State private var busy = true
    @State private var error: String?
    @State private var savedCard: CardModel?
    @State private var askDiscard = false

    var body: some View {
        NavigationStack {
            if let savedCard {
                CardDetailView(card: savedCard, justSaved: true)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Done", action: finish) }
                    }
            } else {
                Form {
                    CueJourneyCard(stage: .review, width: 60)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                    if let image {
                        Section {
                            Image(uiImage: image)
                                .resizable().scaledToFit().frame(maxHeight: 210)
                                .accessibilityLabel("Shared card image")
                        }
                    }
                    if busy { ProgressView("Reading image on this device…") }
                    Section {
                        TextField("Merchant or card name", text: $name)
                        TextField("Card code", text: $code, axis: .vertical)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Picker("Barcode format", selection: $type) {
                            ForEach(BarcodeType.allCases, id: \.self) { Text($0.displayName).tag($0) }
                        }
                        TextField("Member ID (optional)", text: $memberID)
                    } header: {
                        Text("Review found details")
                    } footer: {
                        Text("Edit any suggestion before saving. If the image couldn’t be read, enter the details yourself.")
                    }
                    if let error { Text(error).foregroundStyle(.secondary) }
                    Section {
                        Button("Discard Image", role: .destructive) { askDiscard = true }
                    }
                }
                .navigationTitle("Review Shared Card")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Later") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { save() }
                            .disabled(busy || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                                      code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .confirmationDialog("Discard this import?", isPresented: $askDiscard, titleVisibility: .visible) {
                    Button("Discard Image", role: .destructive) {
                        do { try SharedCardInbox.system().remove(draft); finish() }
                        catch { self.error = String(localized: "The image couldn’t be discarded. Try again.") }
                    }
                }
            }
        }
        .task { await prefill() }
    }

    @MainActor
    private func prefill() async {
        defer { busy = false }
        if let saved = try? alreadySaved() {
            // Recover an interrupted post-save cleanup without creating another card.
            try? SharedCardInbox.system().remove(draft)
            savedCard = saved
            return
        }
        guard let source = UIImage(contentsOfFile: draft.url.path) else { return }
        image = source
        // Deliberately skip the network-backed parser / merchant registry. OCR text
        // is a local editable suggestion, not a confirmed merchant or place.
        async let recognizedText = try? VisionOCRService.shared.analyzeCardImage(source, includeBarcodes: false)
        async let detectedBarcode = BarcodeQualityService.shared.detectBestBarcode(in: source)
        let (ocr, barcode) = await (recognizedText, detectedBarcode)
        if name.isEmpty { name = ocr?.cardName ?? "" }
        if code.isEmpty, let barcode { code = barcode.payload; type = barcode.barcodeType }
        if memberID.isEmpty { memberID = ocr?.memberId ?? "" }
    }

    @MainActor
    private func alreadySaved() throws -> CardModel? {
        let tag = draft.id.uuidString
        // Keep the schema unchanged and the retry token local with the card.
        return try context.fetch(FetchDescriptor<CardModel>()).first { $0.metadata["sharedImportID"] == tag }
    }

    @MainActor
    private func save() {
        do {
            if let existing = try alreadySaved() {
                try? SharedCardInbox.system().remove(draft)
                savedCard = existing
                return
            }
            let keychain = KeychainService()
            let key: SymmetricKey
            if let existing = try keychain.getMasterKey() {
                key = existing
            } else {
                // An unavailable key must not replace the key expected by existing cards.
                let current = try context.fetch(FetchDescriptor<CardModel>())
                guard !current.contains(where: { !$0.payloadEncrypted.isEmpty }) else {
                    throw KeychainService.KeychainError.unexpectedData
                }
                key = try keychain.generateAndStoreMasterKey()
            }
            var metadata = ["sharedImportID": draft.id.uuidString, "geofenceEnabled": "false"]
            if !memberID.isEmpty { metadata["memberId"] = memberID }
            let confirmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            let networkIDs = AlbertHeijnDirectory.matches(confirmedName) ? [AlbertHeijnDirectory.networkID] : []
            let card = try CardModel.createWithEncryptedPayload(
                userId: AppUser.id, name: confirmedName,
                barcodeType: type, payload: code, masterKey: key,
                networkIds: networkIDs, metadata: metadata
            )
            context.insert(card)
            do { try context.save() }
            catch { context.rollback(); throw error }
            // The staged source is not a permanent attachment and is never uploaded.
            try? SharedCardInbox.system().remove(draft)
            reminders.syncCardsToWatch()
            savedCard = card
        } catch {
            self.error = String(localized: "Card wasn’t saved. The image is still in your inbox. Unlock your device and try again.")
        }
    }

    private func finish() {
        didFinish()
        dismiss()
    }
}

struct UserProvidedCardLocationView: View {
    let card: CardModel
    let didFinish: () -> Void
    var firstOffer = true
    var suggestedPin: BranchPresentationSession.Pin? = nil
    var suggestedMerchant: String? = nil
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var manager: GeofenceManager
    @State private var name = ""
    @State private var latitude = ""
    @State private var longitude = ""
    @State private var nearby = false
    @StateObject private var capture = CapturedReminderPin()
    @State private var error = false

    private var coordinate: CLLocationCoordinate2D? {
        guard let a = Double(latitude.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")),
              let b = Double(longitude.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")),
              a.isFinite, b.isFinite else { return nil }
        let coordinate = CLLocationCoordinate2D(latitude: a, longitude: b)
        return CLLocationCoordinate2DIsValid(coordinate) ? coordinate : nil
    }

    var body: some View {
        Form {
            Section {
                TextField("Location name", text: $name)
                TextField("Latitude", text: $latitude).keyboardType(.numbersAndPunctuation)
                TextField("Longitude", text: $longitude).keyboardType(.numbersAndPunctuation)
                Button("Use Current Location") { capture.request() }.disabled(capture.busy)
                if capture.busy { ProgressView("Finding your location…") }
                if let message = capture.message { Text(message).foregroundStyle(.secondary) }
                Toggle("Remind me when nearby", isOn: $nearby)
            } header: {
                Text("Add your own location")
            } footer: {
                Text(suggestedPin == nil
                    ? "Use coordinates you’ve provided yourself. Reminders are optional and use location and notification permissions."
                    : "Confirm or edit this pin. It is saved privately on this device and isn’t contributed to a shared directory.")
            }
            if firstOffer {
                Section { Button("Skip Location") { didFinish() } }
            }
        }
        .navigationTitle(firstOffer ? "Card Saved" : "Card Reminder Location")
        .onReceive(capture.$point) { point in
            guard let point else { return }
            latitude = String(point.latitude)
            longitude = String(point.longitude)
        }
        .onDisappear { capture.cancel() }
        .onAppear {
            name = suggestedMerchant ?? card.metadata["reminderLocationName"] ?? card.locationName ?? card.name
            if let suggestedPin {
                latitude = String(suggestedPin.latitude)
                longitude = String(suggestedPin.longitude)
            } else if card.metadata["reminderLocationSource"] == "userProvided" {
                latitude = card.metadata["reminderLatitude"] ?? ""
                longitude = card.metadata["reminderLongitude"] ?? ""
                nearby = card.isGeofenceEnabled
            }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button(firstOffer ? "Skip" : "Cancel", action: didFinish) }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save Location") {
                    guard let coordinate else { return }
                    // Keep the reminder pin separate from legacy map places. Editing or
                    // replacing a legacy place can never feed a new geofence by accident.
                    card.setMetadata(name.trimmingCharacters(in: .whitespacesAndNewlines), for: "reminderLocationName")
                    card.setMetadata(String(coordinate.latitude), for: "reminderLatitude")
                    card.setMetadata(String(coordinate.longitude), for: "reminderLongitude")
                    card.setMetadata("userProvided", for: "reminderLocationSource")
                    card.isGeofenceEnabled = nearby
                    do { try context.save() }
                    catch { context.rollback(); self.error = true; return }
                    if nearby { manager.enableNearbyRemindersFromUserAction() }
                    else { manager.refreshAfterReminderEdit() }
                    didFinish()
                }
                .disabled(coordinate == nil || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .alert("Couldn’t save the location", isPresented: $error) { Button("OK", role: .cancel) {} }
    }
}

@MainActor
private final class CapturedReminderPin: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var point: CLLocationCoordinate2D?
    @Published private(set) var busy = false
    @Published private(set) var message: String?
    private let manager = CLLocationManager()
    private var requestedAt: Date?
    private var awaitingPermission = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
    }

    func request() {
        message = nil
        switch manager.authorizationStatus {
        case .notDetermined:
            busy = true
            awaitingPermission = true
            manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            start()
        default:
            message = String(localized: "Location isn’t available. You can still enter the coordinates.")
        }
    }

    func cancel() {
        manager.stopUpdatingLocation()
        requestedAt = nil
        awaitingPermission = false
        busy = false
    }

    private func start() {
        busy = true
        awaitingPermission = false
        requestedAt = Date()
        manager.requestLocation()
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            guard self.awaitingPermission else { return }
            switch self.manager.authorizationStatus {
            case .authorizedAlways, .authorizedWhenInUse: self.start()
            case .denied, .restricted: self.cancel(); self.request()
            default: break
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let fix = locations.last else { return }
        let coordinate = fix.coordinate
        let date = fix.timestamp
        let accuracy = fix.horizontalAccuracy
        Task { @MainActor in
            guard let start = self.requestedAt else { return }
            self.cancel()
            guard date >= start, (0...65).contains(accuracy), CLLocationCoordinate2DIsValid(coordinate) else {
                self.message = String(localized: "The location wasn’t precise enough. Try again or enter the coordinates.")
                return
            }
            self.point = coordinate
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            guard self.requestedAt != nil else { return }
            self.cancel()
            self.message = String(localized: "Couldn’t get this location. You can still enter the coordinates.")
        }
    }
}
