import SwiftUI
import SwiftData
import CoreLocation
import CoreGraphics

/// View that displays all locations for a brand/network where the card is accepted
struct CardLocationsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.apiClient) private var apiClient
    @Environment(\.modelContext) private var modelContext

    let card: CardModel
    let networkId: String
    let networkName: String

    @State private var locations: [NetworkLocationWithDistance] = []
    @State private var isLoading = true
    @State private var showingAddLocation = false
    @State private var errorMessage: String?
    @State private var userLocation: CLLocation?
    @State private var merchantDirectory: AlbertHeijnDirectory.Snapshot?
    @State private var placePhotoURLs: [String: URL] = [:]

    private let locationManager = CLLocationManager()

    var body: some View {
        NavigationStack {
            ZStack {
                Color.appBackground
                    .ignoresSafeArea()

                if networkId == AlbertHeijnDirectory.networkID {
                    albertHeijnDirectory
                } else if isLoading {
                    VStack(spacing: 16) {
                        ProgressView()
                            .scaleEffect(1.5)
                        Text("Finding locations...")
                            .font(.subheadline)
                            .foregroundColor(.appLightGray)
                    }
                } else if let errorMessage = errorMessage {
                    VStack(spacing: 16) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 48))
                            .foregroundColor(.orange)
                        Text("Error Loading Locations")
                            .font(.headline)
                        Text(errorMessage)
                            .font(.subheadline)
                            .foregroundColor(.appLightGray)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)

                        Button("Try Again") {
                            fetchLocations()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.appBlue)
                    }
                } else if locations.isEmpty {
                    CardCueEmptyState(kind: .locations, title: "No verified stores yet.",
                                      message: "You can still save a place where you use this card.",
                                      button: "Add a location", action: { showingAddLocation = true })
                    .sheet(isPresented: $showingAddLocation) {
                        NavigationStack {
                            UserProvidedCardLocationView(card: card, didFinish: {
                                showingAddLocation = false
                            }, firstOffer: false)
                            .environmentObject(GeofenceManager.shared)
                        }
                    }
                } else {
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            // Header
                            VStack(spacing: 8) {
                                Text("\(networkName) Locations")
                                    .font(.title2)
                                    .fontWeight(.bold)
                                    .foregroundColor(.appBlue)

                                Text("\(locations.count) location\(locations.count == 1 ? "" : "s") found")
                                    .font(.subheadline)
                                    .foregroundColor(.appLightGray)
                            }
                            .padding(.top, 16)
                            .padding(.bottom, 8)

                            // Add-all shortcut
                            Button {
                                addAllLocations()
                            } label: {
                                Label("Save all", systemImage: "plus.circle.fill")
                                    .font(.subheadline)
                                    .foregroundColor(.appBlue)
                            }
                            .padding(.bottom, 8)

                            // Locations list
                            ForEach(locations) { location in
                                NetworkLocationRow(
                                    location: location,
                                    isSelected: isAdded(location),
                                    isPrimary: isPrimary(location),
                                    merchantName: networkName,
                                    photoURL: placePhotoURLs[PlacePhotoCatalog.networkKey(location.id)]
                                ) {
                                    toggle(location)
                                }
                                .contextMenu {
                                    Button {
                                        makePrimary(location)
                                    } label: {
                                        Label("Make Primary Location", systemImage: "star")
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                        .padding(.bottom, 24)
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Done") {
                        dismiss()
                    }
                    .foregroundColor(.appBlue)
                }
            }
            .onAppear {
                guard networkId != AlbertHeijnDirectory.networkID else { return }
                getUserLocation()
                fetchLocations()
            }
            .task(id: networkId) {
                async let photoURLs = PlacePhotoCatalog.shared.photoIndex()
                if networkId == AlbertHeijnDirectory.networkID {
                    merchantDirectory = await AlbertHeijnDirectory.fetchSnapshot()
                }
                let photos = await photoURLs
                if !Task.isCancelled {
                    placePhotoURLs = photos
                }
            }
        }
    }

    private var albertHeijnDirectory: some View {
        let branches = merchantDirectory?.branches ?? AlbertHeijnDirectory.branches
        let title = merchantDirectory?.coverage == .complete ? "Albert Heijn stores"
            : merchantDirectory?.coverage == .partial ? "Verified stores (partial list)"
            : "Example stores in Zoetermeer"

        return List {
            Section {
                ForEach(branches) { branch in
                    Link(destination: branch.url) {
                        HStack(spacing: 12) {
                            PlacePhotoMark(
                                url: placePhotoURLs[PlacePhotoCatalog.albertHeijnKey(branch.id)],
                                merchantName: "Albert Heijn"
                            )
                            Text(branch.label)
                        }
                    }
                }
                Link("Find all stores on Albert Heijn’s website", destination: AlbertHeijnDirectory.storeFinder)
            } header: {
                Text(title)
            }
            Section("AH Bonuskaart") {
                Text("You can use your Bonuskaart at AH To Go, but regular Bonus offers don’t apply there.")
                Link("Albert Heijn’s card information", destination: AlbertHeijnDirectory.cardRules)
            }
        }
    }

    private func getUserLocation() {
        if let location = locationManager.location {
            userLocation = location
        }
    }

    private func fetchLocations() {
        guard let apiClient = apiClient else {
            errorMessage = String(localized: "Store lookup isn’t available. Try again when you’re connected.")
            isLoading = false
            return
        }

        isLoading = true
        errorMessage = nil

        Task {
            do {
                // Only the public network ID goes to the directory. Sort the returned
                // sample locally without sharing the user's coordinates.
                let response = try await apiClient.getNetworkLocations(networkId: networkId, limit: 1000)

                await MainActor.run {
                    // Convert to locations with distance
                    locations = response.locations.map { location in
                        let distance = userLocation?.distance(from: CLLocation(
                            latitude: location.lat,
                            longitude: location.lon
                        ))

                        return NetworkLocationWithDistance(
                            id: location.id,
                            name: location.name,
                            lat: location.lat,
                            lon: location.lon,
                            radiusMeters: location.radiusMeters,
                            notes: location.notes,
                            distance: distance
                        )
                    }

                    // Sort by distance
                    locations.sort { ($0.distance ?? Double.infinity) < ($1.distance ?? Double.infinity) }
                    // Preserve the previous 100-place display and bulk-save limit.
                    locations = Array(locations.prefix(100))

                    isLoading = false
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    isLoading = false
                }
            }
        }
    }

    // MARK: - Location membership

    /// Is this location currently attached to the card (primary or additional)?
    private func isAdded(_ location: NetworkLocationWithDistance) -> Bool {
        if isPrimary(location) { return true }
        return card.locations?.contains(where: { $0.id == location.id }) ?? false
    }

    private func isPrimary(_ location: NetworkLocationWithDistance) -> Bool {
        card.locationLatitude == location.lat && card.locationLongitude == location.lon
    }

    /// Add or remove a location from the card's geofenced set.
    private func toggle(_ location: NetworkLocationWithDistance) {
        if let existing = card.locations?.first(where: { $0.id == location.id }) {
            modelContext.delete(existing)
        } else if isPrimary(location) {
            // Remove the primary location.
            card.locationName = nil
            card.locationLatitude = nil
            card.locationLongitude = nil
        } else {
            attach(location)
            // First location added also becomes the primary.
            if card.locationLatitude == nil {
                applyAsPrimary(location)
            }
        }
        recordNetworkId()
        card.updatedAt = Date()
        PersistenceHelper.save(modelContext, label: "CardLocationsView.toggle")
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// Promote a location to be the card's primary location.
    private func makePrimary(_ location: NetworkLocationWithDistance) {
        applyAsPrimary(location)
        // Ensure it's also in the additional set so it stays listed as added.
        if card.locations?.contains(where: { $0.id == location.id }) != true {
            attach(location)
        }
        recordNetworkId()
        card.updatedAt = Date()
        PersistenceHelper.save(modelContext, label: "CardLocationsView.makePrimary")
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    /// Add every listed location that isn't already attached.
    private func addAllLocations() {
        for location in locations where !isAdded(location) {
            attach(location)
        }
        if card.locationLatitude == nil, let first = locations.first {
            applyAsPrimary(first)
        }
        recordNetworkId()
        card.updatedAt = Date()
        PersistenceHelper.save(modelContext, label: "CardLocationsView.addAll")
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    private func attach(_ location: NetworkLocationWithDistance) {
        let newLoc = CardLocation(
            id: location.id,
            latitude: location.lat,
            longitude: location.lon,
            name: location.name,
            address: location.notes,
            radius: location.radiusMeters,
            networkId: networkId
        )
        modelContext.insert(newLoc)
        newLoc.card = card
    }

    private func applyAsPrimary(_ location: NetworkLocationWithDistance) {
        card.locationName = location.name
        card.locationLatitude = location.lat
        card.locationLongitude = location.lon
        card.locationRadius = location.radiusMeters
        if let address = location.notes {
            card.setMetadata(address, for: "locationAddress")
        }
    }

    private func recordNetworkId() {
        if card.metadata["networkId"] == nil {
            card.setMetadata(networkId, for: "networkId")
        }
        if !card.networkIds.contains(networkId) {
            card.networkIds.append(networkId)
        }
    }
}

// MARK: - Location Row

struct NetworkLocationRow: View {
    let location: NetworkLocationWithDistance
    let isSelected: Bool
    let isPrimary: Bool
    let merchantName: String
    let photoURL: URL?
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 12) {
                PlacePhotoMark(url: photoURL, merchantName: merchantName, isPrimary: isPrimary)

                // Location info
                VStack(alignment: .leading, spacing: 4) {
                    Text(location.name)
                        .font(.headline)
                        .foregroundColor(.primary)
                        .lineLimit(1)

                    if let notes = location.notes {
                        Text(notes)
                            .font(.caption)
                            .foregroundColor(.appLightGray)
                            .lineLimit(2)
                    }

                    // Distance badge
                    if let distance = location.distance {
                        HStack(spacing: 4) {
                            Image(systemName: "location.fill")
                                .font(.system(size: 10))
                            Text(formatDistance(distance))
                                .font(.caption)
                        }
                        .foregroundColor(.appBlue)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.appBlue.opacity(0.1))
                        .cornerRadius(8)
                    }
                }

                Spacer()

                // Selection indicator
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 24))
                        .foregroundColor(.appGreen)
                }
            }
            .padding(12)
            .background(isPrimary ? Color.appGreen.opacity(0.05) : Color.white)
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isPrimary ? Color.appGreen : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
    }

    private func formatDistance(_ meters: Double) -> String {
        if meters < 1000 {
            return "\(Int(meters))m away"
        } else {
            let km = meters / 1000
            return String(format: "%.1fkm away", km)
        }
    }
}

private struct PlacePhotoMark: View {
    let url: URL?
    let merchantName: String
    var isPrimary = false

    @State private var loaded: (url: URL, image: CGImage)?

    var body: some View {
        Group {
            if let loaded, loaded.url == url {
                Image(decorative: loaded.image, scale: 1)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 44, height: 44)
                    .clipShape(Circle())
            } else {
                CardCueMerchantGlyph(source: .merchant(merchantName), size: 44)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if isPrimary {
                Image(systemName: "star.circle.fill")
                    .foregroundStyle(.white, Color.appGreen)
                    .background(Circle().fill(.white))
            }
        }
        .accessibilityHidden(true)
        .task(id: url) {
            loaded = nil
            guard let url, let image = await PlacePhotoCatalog.shared.thumbnail(at: url),
                  !Task.isCancelled else { return }
            loaded = (url, image)
        }
    }
}

// MARK: - Supporting Models

struct NetworkLocationWithDistance: Identifiable {
    let id: String
    let name: String
    let lat: Double
    let lon: Double
    let radiusMeters: Double
    let notes: String?
    let distance: Double?
}

// Offline starter directory. Only public merchant metadata, never card data.
enum AlbertHeijnDirectory {
    struct Branch: Identifiable {
        let id: String
        let label: String
        let url: URL
    }

    enum Coverage: String, Decodable { case sample, partial, complete }

    struct Snapshot {
        let coverage: Coverage
        let branches: [Branch]
    }

    private struct WireDirectory: Decodable {
        struct Row: Decodable {
            let id: String
            let label: String
            let sourceURL: URL
        }

        let schemaVersion: Int
        let merchantID: String
        let market: String
        let programID: String
        let coverage: Coverage
        let branches: [Row]
    }

    private final class RejectRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    static let networkID = "albert-heijn"
    static let endpoint = URL(string: "https://cardoncue.nathanfennel.com/api/v1/networks/albert-heijn/merchant-directory")!
    static let storeFinder = URL(string: "https://www.ah.nl/winkels")!
    static let cardRules = URL(string: "https://www.ah.nl/privacy/winkelen")!
    static let branches = [
        Branch(id: "1246", label: "AH Broekwegzijde 150", url: URL(string: "https://www.ah.nl/winkels/nederland/zoetermeer/broekwegzijde-150/1246")!),
        Branch(id: "1042", label: "AH Samanthagang 64", url: URL(string: "https://www.ah.nl/winkels/nederland/zoetermeer/samanthagang-64/1042")!),
        Branch(id: "1629", label: "AH XL Westwaarts 41", url: URL(string: "https://www.ah.nl/winkels/nederland/zoetermeer/westwaarts-41/1629")!)
    ]

    static func decodeSnapshot(_ data: Data) -> Snapshot? {
        guard data.count <= 800_000,
              let directory = try? JSONDecoder().decode(WireDirectory.self, from: data),
              directory.schemaVersion == 1, directory.merchantID == networkID,
              directory.market == "NL", directory.programID == "ah-bonuskaart",
              !directory.branches.isEmpty, directory.branches.count <= 2_000 else { return nil }

        var ids = Set<String>()
        var verified = [Branch]()
        for row in directory.branches {
            let url = row.sourceURL
            guard !row.id.isEmpty, row.id.utf8.count <= 12,
                  row.id.utf8.allSatisfy({ (48...57).contains($0) }),
                  !row.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  row.label.utf8.count <= 180, ids.insert(row.id).inserted,
                  url.scheme == "https", url.host == "www.ah.nl",
                  url.user == nil, url.password == nil, url.port == nil,
                  url.query == nil, url.fragment == nil,
                  (url.path.hasPrefix("/winkels/nederland/") || url.path == "/winkel/\(row.id)"),
                  url.lastPathComponent == row.id else { return nil }
            verified.append(Branch(id: row.id, label: row.label, url: url))
        }

        return Snapshot(coverage: directory.coverage, branches: verified)
    }

    static func fetchSnapshot() async -> Snapshot? {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 10
        let session = URLSession(configuration: config, delegate: RejectRedirects(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        do {
            // Exactly one public program URL. Never include a saved card field,
            // user location, login, cookie, query string or request body.
            let (data, response) = try await session.data(from: endpoint)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  http.url == endpoint, http.mimeType == "application/json" else { return nil }
            return decodeSnapshot(data)
        } catch {
            return nil
        }
    }

    static func matches(_ name: String) -> Bool {
        let value = name.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .joined(separator: " ")
        return ["albert heijn", "albert heijn bonuskaart", "ah bonuskaart", "bonuskaart albert heijn", "bonuskaart"].contains(value)
    }

    static func matchesCard(_ card: CardModel) -> Bool {
        matches(card.name) || card.metadata["brandName"].map(matches) == true || card.networkIds.contains(networkID)
            || card.metadata["networkId"] == networkID
    }
}
