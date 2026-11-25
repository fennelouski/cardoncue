import SwiftUI

struct MainView: View {
    @EnvironmentObject var onboardingService: OnboardingService
    @EnvironmentObject var geofenceManager: GeofenceManager
    @Environment(\.scenePhase) private var phase
    @ObservedObject private var branches = BranchSuggestionController.shared
    @State private var pending: [SharedCardInbox.Draft] = []
    @State private var selectedDraft: SharedCardInbox.Draft?
    @State private var showReminderSettings = false

    var body: some View {
        Group {
            if !onboardingService.hasCompletedOnboarding {
                OnboardingView()
            } else {
                CardListView()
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
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if onboardingService.hasCompletedOnboarding {
                Button {
                    showReminderSettings = true
                } label: {
                    Label("Reminder Settings", systemImage: "bell")
                        .font(.caption)
                }
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity)
                .background(.background)
            }
        }
        .task { refreshInbox(); branches.setForeground(phase == .active) }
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
        .sheet(isPresented: $showReminderSettings) {
            NavigationStack {
                Form {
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
                .navigationTitle("Reminder Settings")
                .toolbar { Button("Done") { showReminderSettings = false } }
            }
        }
    }

    private func refreshInbox() {
        pending = (try? SharedCardInbox.system().items()) ?? []
    }
}

#Preview {
    MainView()
        .environmentObject(OnboardingService())
        .environmentObject(GeofenceManager.shared)
}
