import SwiftUI
import CoreLocation
import UserNotifications

/// One place for every app-level preference and permission.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @EnvironmentObject private var geofenceManager: GeofenceManager

    var cloudActivity: CardCloudSync.Activity = .idle
    var syncAvailable = false
    @Binding var syncEnabled: Bool
    var onReplay: () -> Void = {}
    @ObservedObject private var branches = BranchSuggestionController.shared

    @AppStorage("cardSortOption") private var sortOption: CardSortOption = .recentlyAdded
    @AppStorage("cardGroupOption") private var groupOption: CardGroupOption = .brand
    @AppStorage(CardIntelligence.userDefaultsKey) private var useAppleIntelligence = true
    @AppStorage(ReminderTiming.delayKey) private var reminderDelay = ReminderTiming.defaultDelay
    @AppStorage(ReminderTiming.durationKey) private var reminderDuration = ReminderTiming.defaultDuration

    @State private var notificationStatus: UNAuthorizationStatus = .notDetermined
    @State private var showingArchived = false
    @State private var showingDrawingSettings = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        CardCueSyncSettings(activity: cloudActivity, available: syncAvailable, enabled: $syncEnabled)
                    } label: {
                        Label("iCloud", systemImage: "icloud")
                    }
                    .accessibilityIdentifier("settings.iCloud")
                    Button(action: onReplay) {
                        Label("Replay onboarding", systemImage: "play.rectangle")
                    }
                    .accessibilityIdentifier("settings.replayOnboarding")
                }
                permissionsSection
                displaySection
                intelligenceSection
                librarySection
                aboutSection
            }
            .navigationTitle(NSLocalizedString("settings_title", value: "Settings", comment: "Settings screen title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(NSLocalizedString("done", value: "Done", comment: "Done button")) { dismiss() }
                }
            }
            .sheet(isPresented: $showingArchived) { ArchivedCardsView() }
            .sheet(isPresented: $showingDrawingSettings) { DrawingPadSettingsView() }
            .task { await refreshNotificationStatus() }
            .onChange(of: scenePhase) { _, phase in
                // Pick up changes made in the iOS Settings app.
                if phase == .active { Task { await refreshNotificationStatus() } }
            }
        }
    }

    // MARK: Sections

    private var permissionsSection: some View {
        Section {
            Toggle("Nearby reminders", isOn: Binding(
                get: { geofenceManager.nearbyRemindersEnabled },
                set: { enabled in
                    if enabled { geofenceManager.enableNearbyRemindersFromUserAction() }
                    else { geofenceManager.disableNearbyReminders() }
                }
            ))
            if geofenceManager.nearbyRemindersEnabled {
                Picker("Show after", selection: $reminderDelay) {
                    Text("On arrival").tag(0)
                    ForEach(ReminderTiming.delays.dropFirst(), id: \.self) { seconds in
                        reminderTime(seconds).tag(seconds)
                    }
                }
                .accessibilityIdentifier("reminders.delay")
                .accessibilityValue(reminderDelay == 0 ? Text("On arrival") : reminderTime(reminderDelay))
                Picker("Keep visible for", selection: $reminderDuration) {
                    ForEach(ReminderTiming.durations, id: \.self) { seconds in
                        reminderTime(seconds).tag(seconds)
                    }
                }
                .accessibilityIdentifier("reminders.duration")
                .accessibilityValue(reminderTime(reminderDuration))
                Button("Manage Reminder Permissions", action: manageReminderPermissions)
            }
            Toggle("Suggest branch locations", isOn: Binding(
                get: { branches.enabled }, set: { branches.setEnabled($0) }
            ))
        } header: {
            Text("Reminders")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Nearby reminders work at saved places and mapped Albert Heijn stores with a saved Bonuskaart.")
                if geofenceManager.nearbyRemindersEnabled {
                    if geofenceManager.authorizationStatus != .authorizedAlways {
                        Text("Allow location access Always to get reminders when CardOnCue is closed.")
                    }
                    if !geofenceManager.hasPreciseLocation {
                        Text("Turn on Precise Location to detect arrivals.")
                    }
                    Text("Timing applies to your next visit. When iOS pauses CardOnCue, an expired alert may stay until you leave or reopen the app.")
                }
                Text("Suggested branches are checked on this device only while you show a card.")
                Link("© OpenStreetMap contributors", destination: AlbertHeijnReminderStores.attributionURL)
            }
        }
    }

    private func reminderTime(_ seconds: Int) -> Text {
        Text(Duration.seconds(seconds), format: .units(allowed: [.minutes, .seconds], width: .abbreviated))
    }

    private func manageReminderPermissions() {
        switch (geofenceManager.authorizationStatus, notificationStatus) {
        case (.denied, _), (.restricted, _), (_, .denied):
            openAppSettings()
        case (.notDetermined, _), (_, .notDetermined):
            geofenceManager.enableNearbyRemindersFromUserAction()
        default:
            if !geofenceManager.requestBackgroundReminderPermission() { openAppSettings() }
        }
    }

    private var displaySection: some View {
        Section(NSLocalizedString("settings_display", value: "Card List", comment: "")) {
            Picker(NSLocalizedString("sort_by", value: "Sort By", comment: ""), selection: $sortOption) {
                ForEach(CardSortOption.allCases) { Text($0.label).tag($0) }
            }
            Picker(NSLocalizedString("group_by", value: "Group By", comment: ""), selection: $groupOption) {
                ForEach(CardGroupOption.allCases) { Text($0.label).tag($0) }
            }
        }
    }

    private var intelligenceSection: some View {
        Section {
            if CardIntelligence.status == .available {
                Toggle(isOn: $useAppleIntelligence) {
                    Label(NSLocalizedString("settings_ai_toggle", value: "Smart Card Reading", comment: ""), systemImage: "sparkles")
                }
            } else {
                Label(intelligenceUnavailableText, systemImage: "sparkles")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(NSLocalizedString("settings_ai_header", value: "Apple Intelligence", comment: ""))
        } footer: {
            Text(NSLocalizedString("settings_ai_footer",
                value: "When you scan or import a card, Apple Intelligence reads the brand, cardholder, tier and expiry date. It runs entirely on this device.",
                comment: ""))
        }
    }

    private var librarySection: some View {
        Section {
            Button { showingArchived = true } label: {
                Label(NSLocalizedString("archived_cards", value: "Archived Cards", comment: ""), systemImage: "archivebox")
            }
            Button { showingDrawingSettings = true } label: {
                Label(NSLocalizedString("settings_drawing", value: "Icon Drawing Pad", comment: ""), systemImage: "pencil.tip.crop.circle")
            }
        }
        .tint(.primary)
    }

    private var aboutSection: some View {
        Section {
            Link(destination: URL(string: "https://cardoncue.nathanfennel.com/support")!) {
                Label(NSLocalizedString("settings_support", value: "Help & Support", comment: ""), systemImage: "questionmark.circle")
            }
            Link(destination: URL(string: "https://cardoncue.nathanfennel.com/privacy")!) {
                Label(NSLocalizedString("settings_privacy", value: "Privacy Policy", comment: ""), systemImage: "hand.raised")
            }
            Link(destination: URL(string: "https://cardoncue.nathanfennel.com/terms")!) {
                Label(NSLocalizedString("settings_terms", value: "Terms of Use", comment: ""), systemImage: "doc.text")
            }

        } footer: {
            Text("CardOnCue \(appVersion)")
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
        }
        .tint(.primary)
    }

    private func refreshNotificationStatus() async {
        notificationStatus = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    // MARK: Helpers

    private var intelligenceUnavailableText: String {
        switch CardIntelligence.status {
        case .notEnabled: return NSLocalizedString("ai_not_enabled", value: "Turn on Apple Intelligence in the Settings app to use smart card reading.", comment: "")
        case .notReady: return NSLocalizedString("ai_not_ready", value: "Apple Intelligence is still downloading. Check back soon.", comment: "")
        default: return NSLocalizedString("ai_unsupported", value: "Not available on this device. Cards are still read with on-device text recognition.", comment: "")
        }
    }

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    private func openAppSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }
}

#Preview {
    SettingsView(syncEnabled: .constant(true))
        .environmentObject(GeofenceManager.shared)
}
