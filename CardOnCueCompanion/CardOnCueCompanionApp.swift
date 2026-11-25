import SwiftData
import SwiftUI

@main
struct CardOnCueCompanionApp: App {
    private let storage: Result<ModelContainer, Error>

    init() {
        storage = Result {
            let schema = Schema([CardModel.self, CardLocation.self, SavedLocation.self])
            // The existing barcode key is device-only. Do not attach this store to a mirror
            // that could import encrypted card codes this installation cannot read.
            return try ModelContainer(for: schema, configurations: [
                ModelConfiguration(schema: schema, cloudKitDatabase: .none)
            ])
        }
    }

    var body: some Scene {
        WindowGroup {
            switch storage {
            case .success(let container):
                CompanionLibraryView().modelContainer(container)
            case .failure:
                ContentUnavailableView("Couldn’t open your cards",
                                       systemImage: "externaldrive.badge.exclamationmark",
                                       description: Text("Your saved data hasn’t been reset. Quit and reopen CardOnCue to try again."))
            }
        }
    }
}
