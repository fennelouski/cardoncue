import SwiftData
import SwiftUI

@main
@MainActor
struct CardOnCueCompanionApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var cloudSync = CardCloudSync()
    @AppStorage(CardCloudSync.preferenceKey) private var syncEnabled = true
    private var shouldSync: Bool { CardCloudSync.isPreviewEnabled && syncEnabled && scenePhase == .active }
    private let storage: Result<ModelContainer, Error>

    init() {
        storage = Result { try CardCloudSync.localContainer() }
    }

    var body: some Scene {
        WindowGroup {
            switch storage {
            case .success(let container):
                CompanionLibraryView(cloudActivity: cloudSync.activity,
                                     syncAvailable: CardCloudSync.isPreviewEnabled, syncEnabled: $syncEnabled)
                    .cardCloudPreviewBanner()
                    .task {
                        await CardCueBrandCatalog.shared.refreshIfDue()
                    }
                    .onChange(of: scenePhase) { _, phase in
                        guard phase == .active else { return }
                        Task { await CardCueBrandCatalog.shared.refreshIfDue() }
                    }
                    .modelContainer(container)
                    .task(id: shouldSync) {
                        if shouldSync { await cloudSync.whileActive(container) }
                    }
            case .failure:
                ContentUnavailableView("Couldn’t open your cards",
                                       systemImage: "externaldrive.badge.exclamationmark",
                                       description: Text("Your saved data hasn’t been reset. Quit and reopen CardOnCue to try again."))
            }
        }
        #if os(macOS)
        Settings {
            NavigationStack {
                Form {
                    NavigationLink {
                        CardCueSyncSettings(activity: cloudSync.activity,
                                            available: CardCloudSync.isPreviewEnabled, enabled: $syncEnabled)
                    } label: { Label("iCloud", systemImage: "icloud") }
                }
                .navigationTitle("Settings")
            }
            .frame(minWidth: 390, minHeight: 250)
        }
        #endif
    }
}
