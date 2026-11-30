import SwiftUI
import SwiftData

struct MainView: View {
    @EnvironmentObject var onboardingService: OnboardingService
    @EnvironmentObject var geofenceManager: GeofenceManager
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Query private var storedCards: [CardModel]
    var cloudActivity: CardCloudSync.Activity = .idle
    var syncAvailable = false
    @Binding var syncEnabled: Bool
    private var isRestoringCards: Bool { syncAvailable && syncEnabled && cloudActivity == .idle }
    @State private var didCheckInbox = false
    @State private var requestFirstCard: AddCardMethod?
    @StateObject private var onboardingCamera = CameraPermissionManager()
    @Environment(\.scenePhase) private var phase
    @ObservedObject private var branches = BranchSuggestionController.shared
    @State private var pending: [SharedCardInbox.Draft] = []
    @State private var selectedDraft: SharedCardInbox.Draft?
    @State private var showReminderSettings = false
    @State private var replayAfterSettings = false
    @State private var showOnboardingReplay = false
    @State private var replayMethod: AddCardMethod?

    private var canScan: Bool {
        onboardingCamera.isCameraAvailable && onboardingCamera.permissionStatus != .denied
            && onboardingCamera.permissionStatus != .restricted
            && onboardingCamera.permissionStatus != .unavailable
    }

    private var showsWelcome: Bool {
        !onboardingService.hasCompletedOnboarding && sizeClass != .regular
            && storedCards.isEmpty && pending.isEmpty && !isRestoringCards
    }

    var body: some View {
        Group {
            if !didCheckInbox {
                Color.clear
            } else if showsWelcome {
                OnboardingView(canScan: canScan) { method in
                    requestFirstCard = method
                    onboardingService.completeOnboarding()
                } onSkip: {
                    onboardingService.completeOnboarding()
                }
            } else {
                CardListView(requestFirstCard: $requestFirstCard,
                             isRestoringCards: isRestoringCards,
                             cloudWarning: syncAvailable && syncEnabled && cloudActivity.needsAttention,
                             onSettings: { showReminderSettings = true })
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if let draft = pending.first {
                Button {
                    selectedDraft = draft
                } label: {
                    Label("Review shared card", systemImage: "tray.and.arrow.down")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .padding(.horizontal)
                .padding(.vertical, 6)
                .accessibilityHint("Opens a saved image for review. Nothing has been added yet.")
                .background(.background)
            }
        }
        .task {
            refreshInbox()
            didCheckInbox = true
            if !onboardingService.hasCompletedOnboarding {
                if let draft = pending.first { selectedDraft = draft }
                if !storedCards.isEmpty || !pending.isEmpty {
                    onboardingService.completeOnboarding()
                }
            }
            branches.setForeground(phase == .active)
        }
        .onChange(of: storedCards.isEmpty) { _, empty in
            if !empty { onboardingService.completeOnboarding() }
        }
        .onChange(of: phase) { _, value in
            branches.setForeground(value == .active)
            if value == .active {
                refreshInbox()
                geofenceManager.refreshAfterReminderEdit()
            }
        }
        .sheet(item: $selectedDraft, onDismiss: refreshInbox) { draft in
            SharedCardReviewView(draft: draft, didFinish: refreshInbox)
        }
        .fullScreenCover(isPresented: $showOnboardingReplay, onDismiss: {
            requestFirstCard = replayMethod
            replayMethod = nil
        }) {
            OnboardingView(canScan: canScan) { method in
                replayMethod = method
                showOnboardingReplay = false
            } onSkip: {
                showOnboardingReplay = false
            }
        }
        .sheet(isPresented: $showReminderSettings, onDismiss: {
            guard replayAfterSettings else { return }
            replayAfterSettings = false
            showOnboardingReplay = true
        }) {
            NavigationStack {
                Form {
                    NavigationLink {
                        CardCueSyncSettings(activity: cloudActivity, available: syncAvailable, enabled: $syncEnabled)
                    } label: {
                        Label("iCloud", systemImage: "icloud")
                    }
                    .accessibilityIdentifier("settings.iCloud")
                    Button {
                        replayAfterSettings = true
                        showReminderSettings = false
                    } label: {
                        Label("Replay onboarding", systemImage: "play.rectangle")
                    }
                    .accessibilityIdentifier("settings.replayOnboarding")
                    Section {
                        Toggle("Nearby reminders", isOn: Binding(
                            get: { geofenceManager.nearbyRemindersEnabled },
                            set: { enabled in
                                if enabled { geofenceManager.enableNearbyRemindersFromUserAction() }
                                else { geofenceManager.disableNearbyReminders() }
                            }
                        ))
                        if geofenceManager.nearbyRemindersEnabled {
                            Button("Manage Reminder Permissions") {
                                geofenceManager.enableNearbyRemindersFromUserAction()
                            }
                        }
                    } footer: {
                        Text("Reminders use locations you confirm on cards. The notification does not show the card or merchant name.")
                    }
                    Section {
                        Toggle("Suggest branch locations", isOn: Binding(
                            get: { branches.enabled }, set: { branches.setEnabled($0) }
                        ))
                    } footer: {
                        Text("While you show a card, CardOnCue can make one location check to suggest a branch later. Nothing is contributed to anyone else.")
                    }
                }
                .navigationTitle("Settings")
                .toolbar { Button("Done") { showReminderSettings = false } }
            }
        }
    }

    private func refreshInbox() {
        guard !CardCloudSync.isPreviewEnabled && !OnboardingService.motionQA else { return }
        pending = (try? SharedCardInbox.system().items()) ?? []
    }
}

#Preview {
    MainView(syncEnabled: .constant(true))
        .environmentObject(OnboardingService())
        .environmentObject(GeofenceManager.shared)
}
