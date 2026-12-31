import Combine
import Foundation
import UserNotifications
import WatchConnectivity
import WatchKit

@MainActor
final class WatchNotificationManager: NSObject, ObservableObject {
    static let shared = WatchNotificationManager()
    @Published private var wallet = WatchWallet(defaults: .standard)
    @Published var path: [String] = [] {
        didSet {
            if let id = path.last { wallet.select(id, defaults: .standard) }
        }
    }
    var cards: [WatchCardDisplay] { wallet.cards }

    private override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    /// Read the latest context on the main actor, even when activation and
    /// delivery callbacks race. Don't keep a second plaintext barcode cache.
    private func refresh() {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              let data = WCSession.default.receivedApplicationContext["cardsPayload"] as? Data else { return }
        let first = !wallet.received
        do { try wallet.receive(data, defaults: .standard) }
        catch { return }
        WatchBarcodeRenderer.shared.clearCache()
        if first, let id = wallet.selection {
            path = [id]
        } else if let id = path.last, !cards.contains(where: { $0.id == id }) {
            path = []
        }
    }
}

extension WatchNotificationManager: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        Task { @MainActor in
            refresh()
            let id = wallet.reminder(notification.request.content.userInfo, now: Date().timeIntervalSince1970)
            completionHandler(id == nil ? [] : [.banner, .sound])
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        Task { @MainActor in
            defer { completionHandler() }
            guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
            refresh()
            let info = response.notification.request.content.userInfo
            guard let id = wallet.reminder(info, now: Date().timeIntervalSince1970) else { return }
            path = [id]
            WKInterfaceDevice.current().play(.notification)
        }
    }
}

extension WatchNotificationManager: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState,
                             error: Error?) {
        guard error == nil, state == .activated else { return }
        Task { @MainActor in refresh() }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor in refresh() }
    }
}
