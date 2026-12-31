import SwiftUI
import CoreLocation

/// Feedback is sent only after confirmation. Saving a pin uses the same private
/// editor as the rest of the card, with no card or location reporting API.
struct CardUsageFooterView: View {
    @Environment(\.apiClient) private var apiClient
    let card: CardModel
    let addLocation: () -> Void

    @State private var worked: Bool?
    @State private var note = ""
    @State private var submission = UUID()
    @State private var sending = false
    @State private var failed = false
    @State private var sent = false

    var body: some View {
        VStack(spacing: 8) {
            if sent {
                Text(NSLocalizedString("scan_feedback_thanks", comment: "Thanks for the feedback"))
            } else if let apiClient, !UserDefaults.standard.bool(forKey: "scanFeedback_\(card.id)") {
                feedback(client: apiClient)
                    .disabled(sending)
            }
            Button(action: addLocation) {
                Label("Add a location", systemImage: "mappin.and.ellipse")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
        }
        .font(.footnote)
        .padding(.top, 4)
    }

    @ViewBuilder
    private func feedback(client: APIClient) -> some View {
        HStack {
            Text(NSLocalizedString("scan_feedback_prompt", comment: "Did it scan?"))
            Spacer()
            choice(true, title: "scan_feedback_yes", symbol: "hand.thumbsup")
            choice(false, title: "scan_feedback_no", symbol: "hand.thumbsdown")
        }
        if let worked {
            HStack {
                TextField(NSLocalizedString("scan_feedback_note_placeholder", comment: "What happened?"),
                          text: $note)
                    .textFieldStyle(.roundedBorder)
                if sending {
                    ProgressView()
                } else {
                    Button(NSLocalizedString("scan_feedback_send", comment: "Send")) {
                        send(worked: worked, client: client)
                    }
                }
            }
            Button("Cancel", role: .cancel) {
                self.worked = nil
                note = ""
                failed = false
            }
            if failed {
                Text(NSLocalizedString("scan_feedback_submit_failed", comment: "Try again"))
            }
        }
    }

    private func choice(_ value: Bool, title: String, symbol: String) -> some View {
        Button {
            worked = value
            failed = false
        } label: {
            Image(systemName: worked == value ? symbol + ".fill" : symbol)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(NSLocalizedString(title, comment: "Scan outcome")))
        .accessibilityAddTraits(worked == value ? .isSelected : [])
    }

    private func send(worked: Bool, client: APIClient) {
        guard !sending else { return }
        let request = ScanFeedbackRequest(submission: submission, type: card.barcodeType,
                                          worked: worked, note: note)
        let localKey = "scanFeedback_\(card.id)"
        sending = true
        failed = false
        Task { @MainActor in
            defer { sending = false }
            do {
                guard try await client.submitScanFeedback(request).success else {
                    failed = true
                    return
                }
                sent = true
                UserDefaults.standard.set(true, forKey: localKey)
            } catch {
                failed = true
            }
        }
    }
}

/// One-shot current-location fetch. Prefers GeofenceManager's cached fix (the app
/// already monitors location for geofencing); falls back to a single request.
@MainActor
final class OneShotLocation: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation?, Never>?
    private var timeoutTask: Task<Void, Never>?

    func current(timeout: Duration? = nil) async -> CLLocation? {
        if let cached = GeofenceManager.shared.currentLocation,
           cached.timestamp.timeIntervalSinceNow > -300 {
            return cached
        }
        let status = manager.authorizationStatus
        guard status == .authorizedAlways || status == .authorizedWhenInUse else {
            return GeofenceManager.shared.currentLocation
        }
        manager.delegate = self
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled else {
                    continuation.resume(returning: nil)
                    return
                }
                self.continuation = continuation
                manager.requestLocation()
                if let timeout {
                    timeoutTask = Task { [weak self] in
                        try? await Task.sleep(for: timeout)
                        if !Task.isCancelled { self?.resume(with: nil) }
                    }
                }
            }
        } onCancel: {
            Task { @MainActor in self.resume(with: nil) }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let loc = locations.last
        Task { @MainActor in self.resume(with: loc) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.resume(with: GeofenceManager.shared.currentLocation) }
    }

    private func resume(with location: CLLocation?) {
        timeoutTask?.cancel()
        timeoutTask = nil
        manager.stopUpdatingLocation()
        continuation?.resume(returning: location)
        continuation = nil
    }
}
