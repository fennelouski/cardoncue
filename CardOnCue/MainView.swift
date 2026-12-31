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
                geofenceManager.syncCardsToWatch()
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
            SettingsView(cloudActivity: cloudActivity, syncAvailable: syncAvailable,
                         syncEnabled: $syncEnabled) {
                replayAfterSettings = true
                showReminderSettings = false
            }
        }
    }

    private func refreshInbox() {
        guard !CardCloudSync.isPreviewEnabled && !KeychainService.usesTemporaryLibrary else { return }
        pending = (try? SharedCardInbox.system().items()) ?? []
    }
}

#Preview {
    MainView(syncEnabled: .constant(true))
        .environmentObject(OnboardingService())
        .environmentObject(GeofenceManager.shared)
}
