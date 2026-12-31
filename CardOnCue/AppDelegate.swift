import UIKit
import UserNotifications

class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    static var shared: AppDelegate?

    // Navigation state for deep linking
    var pendingCardId: String?
    var pendingAction: NotificationAction = .none

    enum NotificationAction {
        case none
        case openCard(String)
        case selectCard
        case startLiveActivity(String, String, Int)  // cardId, locationName, count
    }

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        AppDelegate.shared = self

        // Set notification delegate
        UNUserNotificationCenter.current().delegate = self

        return true
    }

    // MARK: - UNUserNotificationCenterDelegate

    // Called when notification is received while app is in foreground
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        if Self.isExpiredReminder(notification) { return [] }
        if notification.request.identifier.hasPrefix(GeofenceManager.notificationPrefix) {
            return [.banner, .list, .sound]
        }
        return [.banner, .sound, .badge]
    }

    // Called when user taps on a notification
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        if Self.isExpiredReminder(response.notification) {
            center.removeDeliveredNotifications(withIdentifiers: [response.notification.request.identifier])
            return
        }
        let userInfo = response.notification.request.content.userInfo

        // Parse notification action
        if let action = userInfo["action"] as? String {
            switch action {
            case "openCard":
                if let cardId = userInfo["cardId"] as? String {
                    await MainActor.run {
                        pendingAction = .openCard(cardId)
                        pendingCardId = cardId

                        // Post notification to trigger UI update
                        NotificationCenter.default.post(
                            name: NSNotification.Name("OpenCardFromNotification"),
                            object: nil,
                            userInfo: ["cardId": cardId]
                        )
                    }
                }

            case "selectCard":
                await MainActor.run {
                    pendingAction = .selectCard

                    // Post notification to trigger card selector
                    NotificationCenter.default.post(
                        name: NSNotification.Name("ShowCardSelectorFromNotification"),
                        object: nil,
                        userInfo: userInfo
                    )
                }

            case "startLiveActivity":
                if let cardId = userInfo["cardId"] as? String,
                   let locationName = userInfo["locationName"] as? String,
                   let availableCardsCount = userInfo["availableCardsCount"] as? Int {
                    await MainActor.run {
                        pendingAction = .startLiveActivity(cardId, locationName, availableCardsCount)

                        // Post notification for the main app to handle
                        NotificationCenter.default.post(
                            name: NSNotification.Name("StartLiveActivityFromGeofence"),
                            object: nil,
                            userInfo: [
                                "cardId": cardId,
                                "locationName": locationName,
                                "availableCardsCount": availableCardsCount
                            ]
                        )
                    }
                }

            default: break
            }
        } else if let cardId = userInfo["cardId"] as? String {
            // Legacy fallback - just cardId without action
            await MainActor.run {
                pendingAction = .openCard(cardId)
                pendingCardId = cardId

                NotificationCenter.default.post(
                    name: NSNotification.Name("OpenCardFromNotification"),
                    object: nil,
                    userInfo: ["cardId": cardId]
                )
            }
        }
    }

    private static func isExpiredReminder(_ notification: UNNotification) -> Bool {
        let info = notification.request.content.userInfo
        guard notification.request.identifier.hasPrefix(GeofenceManager.notificationPrefix)
                || info["action"] as? String == "openCard" else { return false }
        guard let expiresAt = info["expiresAt"] as? TimeInterval, expiresAt.isFinite else { return true }
        return Date().timeIntervalSince1970 >= expiresAt
    }

    func clearPendingAction() {
        pendingAction = .none
        pendingCardId = nil
    }
}
