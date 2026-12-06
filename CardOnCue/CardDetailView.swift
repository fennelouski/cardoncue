import SwiftUI
import SwiftData
import CryptoKit

struct AddedPlaceInfo {
    let name: String
    let latitude: Double?
    let longitude: Double?
    let address: String?
}

private struct BarcodeScreenBrightness: UIViewRepresentable {
    let isBoosted: Bool

    func makeUIView(context: Context) -> ScreenView { ScreenView() }

    func updateUIView(_ view: ScreenView, context: Context) {
        if view.isBoosted != isBoosted { view.isBoosted = isBoosted }
    }

    static func dismantleUIView(_ view: ScreenView, coordinator: ()) {
        view.isBoosted = false
    }

    final class ScreenView: UIView {
        var isBoosted = false { didSet { updateBrightness() } }
        private var original: (screen: UIScreen, brightness: CGFloat)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            updateBrightness()
        }

        private func updateBrightness() {
            guard isBoosted, let screen = window?.windowScene?.screen else {
                restoreBrightness()
                return
            }
            if original?.screen !== screen {
                restoreBrightness()
                original = (screen, screen.brightness)
            }
            screen.brightness = 1
        }

        private func restoreBrightness() {
            guard let original else { return }
            if original.screen.brightness == 1 { original.screen.brightness = original.brightness }
            self.original = nil
        }
    }
}

struct CardDetailView: View {
    @ObservedObject private var catalog = CardCueBrandCatalog.shared
    @Environment(\.modelContext) private var modelContext
    @Environment(\.apiClient) private var apiClient
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    let card: CardModel
    var justSaved = false
    
    @State private var brightness: Double = 1.0
    @State private var isScreenBoosted = false
    @State private var didToggleScreenBrightness = false
    @State private var decryptedPayload: String?
    @State private var showingError = false
    @State private var errorMessage = ""
    @State private var isEditing = false
    @State private var editedName: String = ""
    @State private var editedPersonName: String = ""
    @State private var editedLocationName: String = ""
    @State private var editedNote: String = ""
    @State private var editedIcon: CardIcon? = nil
    @State private var showingRescan = false
    @State private var showingAddPlace = false
    @State private var showingMapPicker = false
    @State private var showingIconSelection = false
    @State private var networks: [Network] = []
    @State private var editedWebsiteUrl: String = ""
    @State private var showingUrlShareAlert = false
    @State private var editedFullText: String = ""
    @State private var editedOCRSegments: [OCRField] = []
    @State private var isExtractingText: Bool = false
    @State private var editedAccountNumber = ""
    @State private var editedMembershipNumber = ""
    @State private var editedMemberID = ""
    @State private var editedCardNumber = ""
    @State private var editedPin: String = ""
    @State private var editedCardType: String = ""
    @State private var editedTags: String = ""
    @State private var editedHasExpiry: Bool = false
    @State private var editedExpiry: Date = Date()
    @State private var editedOneTime: Bool = false
    @State private var showingUserProvidedLocation = false
    @State private var showingDeleteConfirm = false

    // Cropped barcode image state
    @State private var croppedBarcodeImage: UIImage? = nil
    @State private var isLoadingCroppedImage: Bool = false

    // Multi-location support
    @State private var showingLocations = false
    @State private var selectedNetworkForLocations: (id: String, name: String)?

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                if justSaved {
                    HStack(spacing: 0) {
                        CueJourneyCard(stage: .saved, width: 50)
                            .frame(width: 69, height: 42)
                        Text("Card saved")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                titleSection
                
                barcodeSection
                
                cardInfoSection

                // OCR extracted text section (edit mode only)
                if isEditing, let ocrData = card.getOCRData() {
                    extractedTextSection(ocrData: ocrData)
                }

                // Extract text button (if has image but no OCR data)
                if isEditing, card.displayImageURL != nil, card.getOCRData() == nil {
                    extractTextButtonSection
                }

                networksSection

                if !(card.locationName ?? "").isEmpty || isEditing {
                    websiteSection
                }

                if isEditing {
                    cardManagementSection
                }
            }
            .padding()
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button(isEditing ? "Done" : "Edit") {
                    if isEditing {
                        saveChanges()
                    }
                    isEditing.toggle()
                }
            }
        }
        .alert("Error", isPresented: $showingError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage)
        }
        .alert("Remove Card?", isPresented: $showingDeleteConfirm) {
            Button("Cancel", role: .cancel) { }
            Button("Move to Archive", role: .destructive) {
                card.archivedAt = Date()
                PersistenceHelper.save(modelContext, label: "CardDetailView.archive")
                dismiss()
            }
            Button("Permanently Delete", role: .destructive) {
                modelContext.delete(card)
                PersistenceHelper.save(modelContext, label: "CardDetailView.delete")
                dismiss()
            }
        } message: {
            Text("Move \"\(card.name)\" to the archive so you can restore it later, or permanently delete it.")
        }
        .alert("Apply to All \(card.brandName) Cards?", isPresented: $showingUrlShareAlert) {
            Button("This Card Only", role: .cancel) { }

            Button("All \(card.brandName) Cards") {
                applyUrlToAllBrandCards()
            }
        } message: {
            Text("Would you like to apply this website URL to all your \(card.brandName) cards?")
        }
        .sheet(isPresented: $showingUserProvidedLocation) {
            NavigationStack {
                UserProvidedCardLocationView(card: card, didFinish: { showingUserProvidedLocation = false }, firstOffer: false)
                    .environmentObject(GeofenceManager.shared)
            }
        }
        .sheet(isPresented: $showingRescan) {
            BarcodeRescanViewForCardModel(card: card) { updatedPayload, updatedType in
                // Update card with new barcode
                Task {
                    await updateCardBarcode(payload: updatedPayload, type: updatedType)
                }
            }
        }
        .task {
            await decryptPayload()
            await loadNetworks()
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else {
                isScreenBoosted = false
                return
            }
            guard !didToggleScreenBrightness, !isEditing,
                  await GeofenceManager.shared.isAtCardLocation(card),
                  !Task.isCancelled, !didToggleScreenBrightness, !isEditing else { return }
            isScreenBoosted = true
        }
        .background {
            BarcodeScreenBrightness(isBoosted: scenePhase == .active && isScreenBoosted)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .sheet(isPresented: $showingMapPicker) {
            AddLocationsOnMapView(card: card)
        }
        .sheet(isPresented: $showingAddPlace) {
            AddPlaceViewForCardModel(card: card) { place in
                editedLocationName = place.name
                if let lat = place.latitude, let lon = place.longitude {
                    let newLoc = CardLocation(
                        latitude: lat,
                        longitude: lon,
                        name: place.name,
                        address: place.address
                    )
                    if card.locations == nil {
                        card.locations = []
                    }
                    newLoc.card = card
                    card.locations?.append(newLoc)
                    modelContext.insert(newLoc)
                    card.updatedAt = Date()
                    PersistenceHelper.save(modelContext, label: "CardDetailView.addPlace")
                }
                Task {
                    await checkDatabaseForPlace(place.name)
                }
            }
        }
        .onAppear {
            editedName = card.name
            editedPersonName = card.metadata["personName"] ?? ""
            editedLocationName = card.locationName ?? ""
            editedNote = card.metadata["note"] ?? ""
            editedIcon = card.getIcon()
            editedWebsiteUrl = card.metadata["websiteUrl"] ?? ""
            editedAccountNumber = card.metadata["accountNumber"] ?? ""
            editedMembershipNumber = card.metadata["membershipNumber"] ?? ""
            editedMemberID = card.metadata["memberId"] ?? ""
            editedCardNumber = card.metadata["cardNumber"] ?? ""
            editedPin = card.metadata["pin"] ?? ""
            editedCardType = card.metadata["cardType"] ?? ""
            editedTags = card.tags.joined(separator: ", ")
            editedHasExpiry = card.validTo != nil
            editedExpiry = card.validTo ?? Date().addingTimeInterval(365 * 24 * 60 * 60)
            editedOneTime = card.oneTime

            // Load OCR data if available
            if let ocrData = card.getOCRData() {
                editedFullText = ocrData.fullText
                editedOCRSegments = ocrData.segments
            }
        }
        .onDisappear {
            isScreenBoosted = false
            didToggleScreenBrightness = false
        }
        .sheet(isPresented: $showingIconSelection) {
            IconSelectionSheet(card: card, selectedIcon: Binding(
                get: { editedIcon },
                set: { selected in
                    editedIcon = selected
                    card.setIcon(selected)
                    let customIcon = selected.map { $0.type != .automatic } ?? false
                    card.setMetadata(customIcon ? "user" : nil, for: "cueIconSource")
                    PersistenceHelper.save(modelContext, label: "CardDetailView.icon")
                }
            ))
        }
        .sheet(isPresented: $showingLocations) {
            if let selected = selectedNetworkForLocations {
                CardLocationsView(
                    card: card,
                    networkId: selected.id,
                    networkName: selected.name
                )
            }
        }
    }
    
    private var titleSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                // Card icon
                Button(action: {
                    if isEditing {
                        showingIconSelection = true
                    }
                }) {
                    CueCardMark(card: card, size: 50)
                        .overlay(
                            Group {
                                if isEditing {
                                    Image(systemName: "pencil.circle.fill")
                                        .font(.system(size: 16))
                                        .foregroundColor(.appBlue)
                                        .background(Color.white)
                                        .clipShape(Circle())
                                        .offset(x: 18, y: -18)
                                }
                            }
                        )
                }
                .disabled(!isEditing)
                
                VStack(alignment: .leading, spacing: 4) {
                    Text(card.name)
                        .font(card.cueBrandStyle?.titleFont(.largeTitle) ?? .largeTitle.bold())
                        .foregroundStyle(.primary)
                    
                    if let personName = card.metadata["personName"], !personName.isEmpty {
                        Text("For: \(personName)")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    
                    if let locationName = card.locationName, !locationName.isEmpty {
                        HStack(spacing: 4) {
                            Image(systemName: "mappin.circle.fill")
                                .foregroundColor(.appBlue)
                                .font(.caption)
                            Text(locationName)
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
        }
        .padding(card.cueBrandStyle == nil ? 0 : 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if let style = card.cueBrandStyle {
                RoundedRectangle(cornerRadius: 14).fill(style.accent.opacity(0.10))
            }
        }
    }

    private func barcodeIcon(for type: BarcodeType) -> String {
        switch type {
        case .qr:
            return "qrcode"
        case .code128, .ean13, .upcA:
            return "barcode"
        case .pdf417:
            return "doc.text"
        case .aztec:
            return "square.grid.2x2"
        case .code39, .itf:
            return "barcode.viewfinder"
        }
    }
    
    private var barcodeSection: some View {
        let generated = generateBarcode()
        let usesCropped = croppedBarcodeImage != nil && (card.prefersCroppedBarcode || generated == nil)
        let displayedImage = usesCropped ? croppedBarcodeImage : generated
        return VStack(spacing: 12) {
            Text("Barcode")
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)

            ZStack {
                Rectangle()
                    .fill(Color.white)
                    .cornerRadius(8)

                if let displayedImage {
                    Button {
                        didToggleScreenBrightness = true
                        isScreenBoosted.toggle()
                    } label: {
                        Group {
                            if usesCropped {
                                croppedBarcodeView(displayedImage)
                            } else {
                                generatedBarcodeView(displayedImage)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Barcode")
                    .accessibilityIdentifier("cardDetail.barcode")
                    .accessibilityAddTraits(isScreenBoosted ? .isSelected : [])
                    .simultaneousGesture(TapGesture(count: 2).onEnded { toggleBarcodeDisplay() })
                    .overlay(alignment: .bottom) {
                        if generated == nil && !card.prefersCroppedBarcode {
                            Text("Using scanned barcode image")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .padding(4)
                                .background(.white.opacity(0.8), in: RoundedRectangle(cornerRadius: 4))
                                .padding(.bottom, 8)
                                .allowsHitTesting(false)
                        }
                    }
                } else {
                    errorStateView
                }
            }
            .frame(height: 200)
            .overlay(alignment: .topTrailing) {
                if generated != nil && croppedBarcodeImage != nil {
                    Image(systemName: "arrow.2.squarepath")
                        .font(.caption)
                        .foregroundStyle(.gray.opacity(0.5))
                        .padding(8)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }

            if isEditing {
                brightnessControlSection
            } else {
                CardUsageFooterView(card: card)
            }
        }
        .onAppear {
            loadCroppedBarcodeImage()
            updateBranchPresentation()
        }
        .onChange(of: decryptedPayload) { _, _ in updateBranchPresentation() }
        .onChange(of: isEditing) { _, _ in updateBranchPresentation() }
        .onDisappear { BranchSuggestionController.shared.end(cardID: card.id) }
    }

    private func updateBranchPresentation() {
        if !isEditing, let decryptedPayload, !decryptedPayload.isEmpty {
            BranchSuggestionController.shared.begin(cardID: card.id, merchant: card.brandName)
        } else {
            BranchSuggestionController.shared.end(cardID: card.id)
        }
    }

    // View for displaying cropped barcode image
    private func croppedBarcodeView(_ image: UIImage) -> some View {
        Image(uiImage: image)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .padding(16)
    }

    // View for displaying generated barcode
    private func generatedBarcodeView(_ image: UIImage) -> some View {
        Image(uiImage: image)
            .interpolation(.none)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .padding(16)
            .brightness(brightness - 1.0)
    }

    // Error state when no barcode is available
    private var errorStateView: some View {
        VStack(spacing: 16) {
            Image(systemName: "barcode.viewfinder")
                .font(.system(size: 48))
                .foregroundColor(.appLightGray)

            Text("Unable to display barcode")
                .font(.subheadline)
                .fontWeight(.medium)
                .foregroundColor(.primary)

            if let payload = decryptedPayload, !payload.isEmpty {
                Text(payload)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                    .multilineTextAlignment(.center)
                    .foregroundColor(.primary)
                    .padding(.horizontal)
            }

            Button(action: {
                showingRescan = true
            }) {
                HStack {
                    Image(systemName: "camera.viewfinder")
                    Text("Rescan Barcode")
                }
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(.white)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(Color.appBlue)
                .cornerRadius(8)
            }
        }
        .padding()
    }

    // Toggle between generated and cropped barcode
    private func toggleBarcodeDisplay() {
        let canGenerate = generateBarcode() != nil
        let hasCropped = croppedBarcodeImage != nil

        // Only toggle if both options exist
        guard canGenerate && hasCropped else { return }

        // Toggle preference and persist to model
        card.prefersCroppedBarcode.toggle()

        // Haptic feedback
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
    }

    // Load cropped barcode image on appear
    private func loadCroppedBarcodeImage() {
        guard !isLoadingCroppedImage else { return }

        isLoadingCroppedImage = true

        Task {
            let cropper = BarcodeImageCropper()

            // Try loading from cache first
            if let cachedURL = card.croppedBarcodeImageURL,
               let cached = cropper.loadCroppedBarcodeImage(from: cachedURL) {
                await MainActor.run {
                    croppedBarcodeImage = cached
                    isLoadingCroppedImage = false
                }
                return
            }

            // Generate and cache if not available
            if let url = await cropper.cropAndCacheBarcodeImage(for: card) {
                card.croppedBarcodeImageURL = url
                if let image = cropper.loadCroppedBarcodeImage(from: url) {
                    await MainActor.run {
                        croppedBarcodeImage = image
                        isLoadingCroppedImage = false
                    }
                }
            }

            await MainActor.run {
                isLoadingCroppedImage = false
            }
        }
    }
    
    private var brightnessControlSection: some View {
        VStack(spacing: 8) {
            HStack {
                Image(systemName: "sun.max.fill")
                    .foregroundColor(.yellow)
                Text("Brightness")
                Spacer()
                Text("\(Int(brightness * 100))%")
                    .foregroundColor(.secondary)
            }
            
            Slider(value: $brightness, in: 0.5...1.5)
        }
        .padding()
        .background(Color.gray.opacity(0.1))
        .cornerRadius(12)
    }
    
    private var cardInfoSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Card Information")
                .font(.headline)
            
            if isEditing {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Card Name")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        TextField("Card Name", text: $editedName)
                            .textFieldStyle(RoundedBorderTextFieldStyle())
                    }
                    
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Person Name (Optional)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        TextField("e.g., John Doe", text: $editedPersonName)
                            .textFieldStyle(RoundedBorderTextFieldStyle())
                            .autocapitalization(.words)
                    }
                    
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Place Name (Optional)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        TextField("e.g., Local Library", text: $editedLocationName)
                            .textFieldStyle(RoundedBorderTextFieldStyle())
                            .autocapitalization(.words)
                            .onChange(of: editedLocationName) { oldValue, newValue in
                                // Capitalize first letter of each word
                                let capitalized = newValue.split(separator: " ")
                                    .map { $0.prefix(1).capitalized + $0.dropFirst().lowercased() }
                                    .joined(separator: " ")
                                if capitalized != newValue {
                                    editedLocationName = capitalized
                                }
                            }
                    }
                    
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Note (Optional)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        TextField("Add a note about this card...", text: $editedNote, axis: .vertical)
                            .textFieldStyle(RoundedBorderTextFieldStyle())
                            .lineLimit(3...6)
                    }

                    TextField("Membership number", text: $editedMembershipNumber)
                        .textFieldStyle(.roundedBorder)
                    TextField("Account number", text: $editedAccountNumber)
                        .textFieldStyle(.roundedBorder)
                    TextField("Member ID", text: $editedMemberID)
                        .textFieldStyle(.roundedBorder)
                    TextField("Card number", text: $editedCardNumber)
                        .textFieldStyle(.roundedBorder)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("PIN (Optional)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        TextField("Enter PIN code", text: $editedPin)
                            .textFieldStyle(RoundedBorderTextFieldStyle())
                            .keyboardType(.numberPad)
                    }
                }
            } else {
                // Only show meaningful information - removed useless "Type Code 39"
                if let validTo = card.validTo {
                    DetailInfoRow(
                        label: "Expires",
                        value: validTo.formatted(date: .abbreviated, time: .omitted),
                        valueColor: card.isExpired ? Color.red : .primary
                    )
                }
                
                if card.oneTime {
                    DetailInfoRow(
                        label: "One-Time Use",
                        value: card.usedAt != nil ? "Used" : "Available",
                        valueColor: card.usedAt != nil ? Color.red : Color.green
                    )
                }
                
                if let note = card.metadata["note"], !note.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Note")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Text(note)
                            .font(.body)
                            .foregroundColor(.primary)
                    }
                    .padding(.top, 4)
                }

                if let payload = decryptedPayload, !payload.isEmpty {
                    CardCopyField(label: "Card code", value: payload)
                }

                ForEach(CardIdentifierField.savedFields(in: card.metadata)) { field in
                    CardCopyField(label: field.label, value: field.value)
                }

            }
        }
        .padding()
        .background(Color.gray.opacity(0.1))
        .cornerRadius(12)
    }

    private var cardManagementSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Settings")
                .font(.headline)

            // Tags
            VStack(alignment: .leading, spacing: 8) {
                Text("Tags (comma separated)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                TextField("e.g., Grocery, Membership", text: $editedTags)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                    .autocapitalization(.words)
            }

            // Card type
            VStack(alignment: .leading, spacing: 8) {
                Text("Card Type (Optional)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                TextField("e.g., Gift Card", text: $editedCardType)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
            }

            // Expiry date
            Toggle("Has Expiry Date", isOn: $editedHasExpiry)
                .tint(.appPrimary)
            if editedHasExpiry {
                DatePicker("Expires On", selection: $editedExpiry, displayedComponents: .date)
                    .datePickerStyle(.compact)
            }

            // One-time use + used reset
            Toggle("One-Time Use Card", isOn: $editedOneTime)
                .tint(.appPrimary)
            if card.oneTime {
                HStack {
                    Text("Status")
                        .foregroundColor(.secondary)
                    Spacer()
                    Text(card.usedAt != nil ? "Used" : "Available")
                        .foregroundColor(card.usedAt != nil ? .red : .green)
                    Button(card.usedAt != nil ? "Mark Unused" : "Mark Used") {
                        card.usedAt = card.usedAt == nil ? Date() : nil
                        card.updatedAt = Date()
                        PersistenceHelper.save(modelContext, label: "CardDetailView.toggleUsed")
                    }
                    .font(.caption)
                    .buttonStyle(.bordered)
                }
            }

            Button {
                showingUserProvidedLocation = true
            } label: {
                Label("Manage Nearby Reminder", systemImage: "location")
            }

            if card.metadata["reminderLocationSource"] == "userProvided" || AlbertHeijnDirectory.matchesCard(card) {
                Toggle("Location Notifications", isOn: Binding(
                    get: { card.isGeofenceEnabled },
                    set: { newValue in
                        card.isGeofenceEnabled = newValue
                        if PersistenceHelper.save(modelContext, label: "CardDetailView.geofenceToggle") {
                            if newValue { GeofenceManager.shared.enableNearbyRemindersFromUserAction() }
                            else { GeofenceManager.shared.refreshAfterReminderEdit() }
                        }
                    }
                ))
                .tint(.appPrimary)
            }

            // Geofence radius for the primary location
            if card.metadata["reminderLocationSource"] == "userProvided" {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Notification Radius: \(Int(card.locationRadius)) m")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Slider(
                        value: Binding(
                            get: { card.locationRadius },
                            set: { card.locationRadius = $0 }
                        ),
                        in: 50...1000,
                        step: 50
                    )
                    .tint(.appPrimary)
                }
            }

            Divider()

            // Permanent delete
            Button(role: .destructive) {
                showingDeleteConfirm = true
            } label: {
                HStack {
                    Image(systemName: "trash")
                    Text("Delete Card")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(.red)
        }
        .padding()
        .background(Color.gray.opacity(0.1))
        .cornerRadius(12)
    }

    private var networksSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Where This Card Can Be Used")
                .font(.headline)
                .foregroundColor(.primary)

            Button(action: { showingMapPicker = true }) {
                HStack {
                    Image(systemName: "map.fill")
                    Text("Add Locations on Map")
                }
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(.appBlue)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.appBlue.opacity(0.12))
                .cornerRadius(8)
            }

            let hasLocation = !(card.locationName ?? "").isEmpty
            let hasNetworks = !networks.isEmpty

            if !hasLocation && !hasNetworks {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 2) {
                        CardCueArt(kind: .locations).scaleEffect(0.42).frame(width: 54, height: 39)
                        Text("No verified stores yet.").font(.subheadline.weight(.semibold))
                    }
                    Button("Add a location") { showingUserProvidedLocation = true }
                        .frame(minHeight: 44)
                }
            } else {
                // Show location name first if it exists
                if let locationName = card.locationName, !locationName.isEmpty {
                    HStack(spacing: 12) {
                        Image(systemName: "mappin.circle.fill")
                            .foregroundColor(.appBlue)
                            .font(.title3)
                            .frame(width: 30)

                        VStack(alignment: .leading, spacing: 4) {
                            Text(locationName)
                                .font(.body)
                                .foregroundColor(.primary)

                            Text("Location")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }

                        Spacer()
                    }
                    .padding(.vertical, 8)

                    if hasNetworks {
                        Divider()
                    }
                }

                // Show curated networks
                ForEach(networks) { network in
                    VStack(spacing: 8) {
                        HStack(spacing: 12) {
                            CardCueMerchantGlyph(source: .merchant(network.name), size: 30,
                                                 fallbackSymbol: network.category.icon)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(network.name)
                                    .font(.body)
                                    .foregroundColor(.primary)

                                Text(network.category.displayName)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }

                            Spacer()
                        }
                        .padding(.vertical, 8)

                        // View All Locations button
                        Button(action: {
                            selectedNetworkForLocations = (id: network.id, name: network.name)
                            showingLocations = true
                        }) {
                            HStack {
                                Image(systemName: "mappin.and.ellipse")
                                    .font(.caption)
                                Text("View All Locations")
                                    .font(.caption)
                                    .fontWeight(.medium)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                            }
                            .foregroundColor(.appBlue)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.appBlue.opacity(0.1))
                            .cornerRadius(8)
                        }
                    }

                    if network != networks.last {
                        Divider()
                    }
                }

                Button(action: {
                    showingAddPlace = true
                }) {
                    HStack {
                        Image(systemName: "plus.circle.fill")
                        Text("Add Another Place")
                    }
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .foregroundColor(.appBlue)
                    .padding(.top, 8)
                }
            }
        }
        .padding()
        .background(Color.gray.opacity(0.1))
        .cornerRadius(12)
    }
    
    private var websiteSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Website")
                .font(.headline)

            if isEditing {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Website URL (Optional)")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    HStack {
                        Image(systemName: "link")
                            .foregroundColor(.appBlue)

                        TextField("https://example.com", text: $editedWebsiteUrl)
                            .textFieldStyle(RoundedBorderTextFieldStyle())
                            .keyboardType(.URL)
                            .autocapitalization(.none)
                            .autocorrectionDisabled()
                    }
                }
            } else if let websiteUrl = card.metadata["websiteUrl"], !websiteUrl.isEmpty {
                HStack {
                    Image(systemName: "link")
                        .foregroundColor(.appBlue)

                    Link(websiteUrl, destination: URL(string: websiteUrl) ?? URL(string: "https://example.com")!)
                        .font(.subheadline)
                        .foregroundColor(.appBlue)

                    Spacer()

                    Image(systemName: "arrow.up.right.square")
                        .foregroundColor(.appBlue)
                        .font(.caption)
                }
            }
        }
        .padding()
        .background(Color.gray.opacity(0.1))
        .cornerRadius(12)
    }

    // MARK: - OCR Sections

    private func extractedTextSection(ocrData: OCRData) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Extracted Text")
                    .font(.headline)

                Spacer()

                // Clear all extracted text
                Button(role: .destructive) {
                    card.setOCRData(nil)
                    editedFullText = ""
                    editedOCRSegments = []
                    PersistenceHelper.save(modelContext, label: "CardDetailView.clearOCR")
                } label: {
                    Image(systemName: "trash")
                        .font(.caption)
                        .foregroundColor(.red)
                }

                // Show extraction date and confidence
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Extracted: \(ocrData.extractedAt.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    Text("Confidence: \(Int(ocrData.confidence * 100))%")
                        .font(.caption2)
                        .foregroundColor(ocrData.confidence > 0.7 ? .green : .orange)
                }
            }

            // Full text editor
            VStack(alignment: .leading, spacing: 8) {
                Text("Full Text")
                    .font(.caption)
                    .foregroundColor(.secondary)

                TextEditor(text: $editedFullText)
                    .frame(minHeight: 100, maxHeight: 200)
                    .padding(8)
                    .background(Color.white)
                    .cornerRadius(8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.gray.opacity(0.3), lineWidth: 1)
                    )
            }

            Divider()
                .padding(.vertical, 4)

            // Segmented fields
            VStack(alignment: .leading, spacing: 12) {
                Text("Detected Fields")
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .foregroundColor(.secondary)

                ForEach($editedOCRSegments) { $segment in
                    OCRFieldRow(field: $segment)
                }
            }
        }
        .padding()
        .background(Color.gray.opacity(0.1))
        .cornerRadius(12)
    }

    private var extractTextButtonSection: some View {
        VStack(spacing: 12) {
            Text("Extract text from card image")
                .font(.subheadline)
                .foregroundColor(.secondary)

            Button(action: {
                extractTextFromImage()
            }) {
                HStack(spacing: 8) {
                    if isExtractingText {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: "doc.text.viewfinder")
                        Text("Extract Text")
                            .fontWeight(.semibold)
                    }
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Color.appBlue)
                .cornerRadius(12)
            }
            .disabled(isExtractingText)
        }
        .padding()
        .background(Color.gray.opacity(0.1))
        .cornerRadius(12)
    }

    private func decryptPayload() async {
        // Get the master key from KeychainService
        let keychainService = KeychainService()
        
        do {
            guard let masterKey = try keychainService.getMasterKey() else {
                errorMessage = "Unable to decrypt card. Master key not found."
                showingError = true
                return
            }
            
            decryptedPayload = try card.decryptPayload(masterKey: masterKey)
        } catch {
            errorMessage = "Failed to decrypt card: \(error.localizedDescription)"
            showingError = true
        }
    }
    
    private func generateBarcode() -> UIImage? {
        guard let payload = decryptedPayload else {
            return nil
        }
        
        let service = BarcodeService()
        let size = card.barcodeType.isTwoDimensional
            ? CGSize(width: 800, height: 800)
            : CGSize(width: 600, height: 300)
        
        do {
            return try service.renderBarcode(payload: payload, type: card.barcodeType, size: size)
        } catch {
            print("Error generating barcode: \(error)")
            return nil
        }
    }

    private func extractTextFromImage() {
        guard let imageURLString = card.displayImageURL else {
            errorMessage = "No card image available to extract text from"
            showingError = true
            return
        }

        guard let image = CardImageStorageService.shared.loadStoredImage(imageURLString) else {
            errorMessage = "Failed to load card image"
            showingError = true
            return
        }

        isExtractingText = true

        Task {
            do {
                let ocrResult = try await VisionOCRService.shared.analyzeCardImage(image, includeBarcodes: false)
                let analysis = await CardDataParser.shared.parseFromVisionOCR(
                    ocrResult,
                    includeLocationSuggestions: false
                )
                let ocrData = analysis.ocrData

                await MainActor.run {
                    // Save to card
                    card.setOCRData(ocrData)

                    // Update edit state
                    editedFullText = ocrData.fullText
                    editedOCRSegments = ocrData.segments

                    isExtractingText = false

                    // Save to context
                    PersistenceHelper.save(modelContext, label: "CardDetailView.extractText")
                }
            } catch {
                await MainActor.run {
                    isExtractingText = false
                    errorMessage = "Failed to extract text: \(error.localizedDescription)"
                    showingError = true
                }
            }
        }
    }

    private func loadNetworks() async {
        // Load networks from curated data
        let curatedNetworks = loadCuratedNetworks()
        let cardNetworkIds = card.networkIds
        
        await MainActor.run {
            let isAlbertHeijn = AlbertHeijnDirectory.matchesCard(card)
            networks = curatedNetworks.filter { network in
                if network.id == AlbertHeijnDirectory.networkID {
                    return isAlbertHeijn || cardNetworkIds.contains(network.id)
                }
                return cardNetworkIds.isEmpty
                    ? network.matches(card.name)
                    : cardNetworkIds.contains(network.id)
            }
        }
    }
    
    private func loadCuratedNetworks() -> [Network] {
        // Load from curated networks JSON or use hardcoded common ones
        return [
            Network(
                id: AlbertHeijnDirectory.networkID,
                name: "Albert Heijn",
                canonicalNames: ["Albert Heijn", "AH Bonuskaart", "Albert Heijn Bonuskaart"],
                category: .grocery,
                isLargeArea: false,
                defaultRadiusMeters: 100,
                tags: ["membership", "grocery"]
            ),
            Network(
                id: "costco",
                name: "Costco Wholesale",
                canonicalNames: ["Costco", "Costco Wholesale", "Costco Warehouse"],
                category: .grocery,
                isLargeArea: false,
                defaultRadiusMeters: 100,
                tags: ["membership", "grocery"]
            ),
            Network(
                id: "whole-foods",
                name: "Whole Foods Market",
                canonicalNames: ["Whole Foods", "Whole Foods Market"],
                category: .grocery,
                isLargeArea: false,
                defaultRadiusMeters: 80,
                tags: ["grocery", "organic"]
            ),
            Network(
                id: "kohls",
                name: "Kohl's",
                canonicalNames: ["Kohl's", "Kohls"],
                category: .retail,
                isLargeArea: false,
                defaultRadiusMeters: 100,
                tags: ["retail"]
            )
        ]
    }
    
    private func saveChanges() {
        let previousCategoryIcon = (card.categories.first ?? .card).sfSymbol
        let nameChanged = editedName != card.name
        card.name = editedName
        if nameChanged {
            card.setMetadata(nil, for: "cueIssuerName")
        }
        
        // Store person name in metadata
        if editedPersonName.isEmpty {
            card.metadata.removeValue(forKey: "personName")
        } else {
            card.metadata["personName"] = editedPersonName
        }
        
        // Capitalize place name properly
        let capitalizedPlaceName = editedLocationName.split(separator: " ")
            .map { $0.prefix(1).capitalized + $0.dropFirst().lowercased() }
            .joined(separator: " ")
        let locationChanged = editedLocationName != (card.locationName ?? "")
        if locationChanged {
            card.locationName = capitalizedPlaceName.isEmpty ? nil : capitalizedPlaceName
        }
        
        if editedNote.isEmpty {
            card.metadata.removeValue(forKey: "note")
        } else {
            card.metadata["note"] = editedNote
        }

        // Save PIN
        for (field, value) in [("accountNumber", editedAccountNumber), ("membershipNumber", editedMembershipNumber),
                               ("memberId", editedMemberID), ("cardNumber", editedCardNumber)] {
            card.setMetadata(value.isEmpty ? nil : value, for: field)
        }

        if editedPin.isEmpty {
            card.metadata.removeValue(forKey: "pin")
        } else {
            card.metadata["pin"] = editedPin
        }

        // Save card type
        if editedCardType.isEmpty {
            card.metadata.removeValue(forKey: "cardType")
        } else {
            card.metadata["cardType"] = editedCardType
        }

        // Website URL handling
        let originalUrl = card.metadata["websiteUrl"] ?? ""
        let urlChanged = editedWebsiteUrl != originalUrl

        if urlChanged && !editedWebsiteUrl.isEmpty {
            // Validate URL format
            if isValidUrl(editedWebsiteUrl) {
                card.setMetadata(editedWebsiteUrl, for: "websiteUrl")
                showingUrlShareAlert = true
            }
        } else if editedWebsiteUrl.isEmpty && !originalUrl.isEmpty {
            card.setMetadata(nil, for: "websiteUrl")
        }

        if (nameChanged || locationChanged), card.metadata["cueIconSource"] != "user",
           let icon = card.getIcon(), icon.type == .sfSymbol, icon.value == previousCategoryIcon,
           icon.colorHex == nil, icon.backgroundColorHex == nil {
            let fallback = CardIcon.sfSymbol((card.categories.first ?? .card).sfSymbol)
            card.setIcon(fallback)
            editedIcon = fallback
        }

        // Save OCR data if edited
        if var ocrData = card.getOCRData() {
            // Update with edited values
            ocrData = OCRData(
                fullText: editedFullText,
                segments: editedOCRSegments,
                extractedAt: ocrData.extractedAt,
                confidence: ocrData.confidence,
                algorithmVersion: ocrData.algorithmVersion
            )
            card.setOCRData(ocrData)
        }

        // Save tags
        card.tags = editedTags
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        // Save expiry and one-time flag
        card.validTo = editedHasExpiry ? editedExpiry : nil
        card.oneTime = editedOneTime

        card.updatedAt = Date()

        // Check database for matching networks after updating place name
        if !capitalizedPlaceName.isEmpty {
            Task {
                await checkDatabaseForPlace(capitalizedPlaceName)
            }
        }
        
        // Save to SwiftData context
        PersistenceHelper.save(modelContext, label: "CardDetailView.saveChanges")
    }
    
    private func checkDatabaseForPlace(_ placeName: String) async {
        // Check curated networks for matches
        let curatedNetworks = loadCuratedNetworks()
        let matchedNetworks = curatedNetworks.filter { network in
            network.matches(placeName)
        }
        
        await MainActor.run {
            if !matchedNetworks.isEmpty {
                // Update card's networkIds if we found matches
                let matchedIds = matchedNetworks.map { $0.id }
                card.networkIds = Array(Set(card.networkIds + matchedIds))
                
                // Reload networks to show the new matches
                Task {
                    await loadNetworks()
                }
            }
        }
    }
    
    private func updateCardBarcode(payload: String, type: BarcodeType) async {
        let keychainService = KeychainService()
        
        do {
            guard let masterKey = try keychainService.getMasterKey() else {
                errorMessage = "Unable to encrypt card. Master key not found."
                showingError = true
                return
            }
            
            // Encrypt the new payload
            guard let data = payload.data(using: .utf8) else {
                errorMessage = "Invalid payload data"
                showingError = true
                return
            }
            
            let nonce = AES.GCM.Nonce()
            let sealedBox = try AES.GCM.seal(data, using: masterKey, nonce: nonce)
            
            // Combine nonce, ciphertext, and tag into single Data blob
            var encryptedData = Data()
            encryptedData.append(nonce.withUnsafeBytes { Data($0) })
            encryptedData.append(sealedBox.ciphertext)
            encryptedData.append(sealedBox.tag)
            
            // Update card
            card.payloadEncrypted = encryptedData
            card.barcodeType = type
            card.updatedAt = Date()
            
            // Refresh decrypted payload
            decryptedPayload = payload

            // Save to SwiftData context
            PersistenceHelper.save(modelContext, label: "CardDetailView.updateBarcode")
        } catch {
            errorMessage = "Failed to update barcode: \(error.localizedDescription)"
            showingError = true
        }
    }

    private func isValidUrl(_ urlString: String) -> Bool {
        guard let url = URL(string: urlString) else { return false }
        return url.scheme == "http" || url.scheme == "https"
    }

    private func applyUrlToAllBrandCards() {
        let brandName = card.brandName
        let websiteUrl = editedWebsiteUrl

        // Fetch all non-archived cards
        let allCards = try? modelContext.fetch(FetchDescriptor<CardModel>(
            predicate: #Predicate { card in
                card.archivedAt == nil
            }
        ))

        guard let cards = allCards else { return }

        for otherCard in cards {
            if otherCard.brandName == brandName {
                otherCard.setMetadata(websiteUrl, for: "websiteUrl")
            }
        }

        PersistenceHelper.save(modelContext, label: "CardDetailView.propagateWebsite")
    }
}

// Rescan view for CardModel - uses the actual scanner
struct BarcodeRescanViewForCardModel: View {
    @Environment(\.dismiss) var dismiss
    @Environment(\.modelContext) private var modelContext
    let card: CardModel
    let onBarcodeScanned: (String, BarcodeType) -> Void
    
    @State private var scannedCode: String?
    @State private var detectedBarcodeType: BarcodeType?
    @State private var showingSaveSheet = false
    @State private var resetScanner = false
    
    var body: some View {
        #if !os(visionOS)
        NavigationStack {
            BarcodeScannerViewForRescan(
                resetTrigger: resetScanner,
                onBarcodeScanned: { code, type in
                    scannedCode = code
                    detectedBarcodeType = type
                    showingSaveSheet = true
                }
            )
            .sheet(isPresented: $showingSaveSheet) {
                if let code = scannedCode, let type = detectedBarcodeType {
                    RescanConfirmationView(
                        card: card,
                        newPayload: code,
                        newType: type,
                        onConfirm: {
                            onBarcodeScanned(code, type)
                            dismiss()
                        },
                        onCancel: {
                            showingSaveSheet = false
                            // Reset scanner to allow rescanning
                            resetScanner.toggle()
                            scannedCode = nil
                            detectedBarcodeType = nil
                        }
                    )
                }
            }
        }
        #else
        NavigationView {
            Text("Barcode scanning is not available on this device.")
                .foregroundColor(.secondary)
                .padding()
        }
        #endif
    }
}

#if !os(visionOS)
// Wrapper for BarcodeScannerView that handles rescan mode
struct BarcodeScannerViewForRescan: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var scanner = BarcodeScannerViewModel()
    let resetTrigger: Bool
    let onBarcodeScanned: (String, BarcodeType) -> Void
    
    @State private var scannedCode: String?
    @State private var detectedBarcodeType: BarcodeType?
    
    var body: some View {
        ZStack {
            // Camera preview
            CameraPreviewView(session: scanner.session)
                .ignoresSafeArea()
            
            // Overlay (same as main scanner)
            VStack {
                // Top gradient
                LinearGradient(
                    gradient: Gradient(colors: [
                        Color.black.opacity(0.6),
                        Color.clear
                    ]),
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 120)
                
                Spacer()
                
                // Scanning frame
                VStack(spacing: 16) {
                    Text("Position barcode within frame")
                        .font(.subheadline)
                        .foregroundColor(.white)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 8)
                        .background(Color.black.opacity(0.6))
                        .cornerRadius(8)
                    
                    // Scanning rectangle
                    ZStack {
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(scanner.barcodeDetected ? Color.appGreen : (scanner.isScanning ? Color.white.opacity(0.8) : Color.white), lineWidth: 3)
                            .frame(width: 280, height: 180)
                            .animation(.easeInOut(duration: 0.3), value: scanner.barcodeDetected)
                        
                        // Corner indicators
                        ScannerCorners(isDetected: scanner.barcodeDetected)
                    }
                    .frame(height: 200)
                }
                
                Spacer()
                
                // Bottom controls gradient
                LinearGradient(
                    gradient: Gradient(colors: [
                        Color.clear,
                        Color.black.opacity(0.6)
                    ]),
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 180)
                .overlay(
                    VStack(spacing: 16) {
                        Spacer()
                        
                        // Show Continue button when barcode detected
                        if scanner.barcodeDetected && !scanner.scanSuccess {
                            Button(action: {
                                scanner.confirmBarcodeSelection()
                            }) {
                                HStack(spacing: 12) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.title3)
                                    Text("Continue")
                                        .font(.headline)
                                }
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                                .background(Color.appPrimary)
                                .cornerRadius(12)
                            }
                            .padding(.horizontal, 24)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                        
                        Spacer()
                            .frame(height: 32)
                    }
                )
            }
            
            // Success overlay
            if scanner.scanSuccess {
                Color.appGreen.opacity(0.3)
                    .ignoresSafeArea()
                    .overlay(
                        VStack {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 80))
                                .foregroundColor(.white)
                            Text("Barcode Scanned!")
                                .font(.title2)
                                .fontWeight(.bold)
                                .foregroundColor(.white)
                        }
                    )
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button("Cancel") {
                    scanner.stopScanning()
                    dismiss()
                }
                .foregroundColor(.white)
            }
            
            ToolbarItem(placement: .principal) {
                Text("Rescan Barcode")
                    .foregroundColor(.white)
                    .fontWeight(.semibold)
            }
        }
        .toolbarBackground(Color.black.opacity(0.6), for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .onAppear {
            scanner.resetScanning()
        }
        .onDisappear {
            scanner.stopScanning()
        }
        .onChange(of: resetTrigger) { _, _ in
            // Reset scanner when reset trigger changes
            scanner.resetScanning()
        }
        .onChange(of: scanner.scanSuccess) { oldValue, newValue in
            // Wait for scan success before showing confirmation
            if newValue, let code = scanner.scannedCode, let type = scanner.detectedType {
                // Small delay to show success animation
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    onBarcodeScanned(code, type)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

// Confirmation view for rescan
struct RescanConfirmationView: View {
    @Environment(\.dismiss) var dismiss
    let card: CardModel
    let newPayload: String
    let newType: BarcodeType
    let onConfirm: () -> Void
    let onCancel: () -> Void
    
    var body: some View {
        NavigationView {
            VStack(spacing: 24) {
                VStack(spacing: 16) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 60))
                        .foregroundColor(.appGreen)
                    
                    Text("Barcode Scanned Successfully")
                        .font(.title2)
                        .fontWeight(.bold)
                    
                    Text("Update \"\(card.name)\" with the new barcode?")
                        .font(.body)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
                .padding(.top, 40)
                
                Spacer()
                
                VStack(spacing: 12) {
                    Button(action: onConfirm) {
                        Text("Update Card")
                            .font(.headline)
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(Color.appPrimary)
                            .cornerRadius(12)
                    }
                    
                    Button(action: onCancel) {
                        Text("Cancel")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 40)
            }
            .navigationTitle("Confirm Update")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
#endif

// Add Place view for CardModel
struct AddPlaceViewForCardModel: View {
    @Environment(\.dismiss) var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.apiClient) private var apiClient
    let card: CardModel
    let onPlaceAdded: (AddedPlaceInfo) -> Void

    private let keychainService = KeychainService()

    @State private var placeName: String = ""
    @State private var locationLatitude: Double? = nil
    @State private var locationLongitude: Double? = nil
    @State private var locationAddress: String? = nil
    @State private var notes: String = ""
    @State private var isSubmitting = false
    @State private var showError = false
    @State private var errorMessage = ""
    @State private var showSuccess = false

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 24) {
                    // Location Search with autocomplete
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            Image(systemName: "location.fill")
                                .foregroundColor(.appBlue)
                                .frame(width: 20)
                            Text("Location")
                                .font(.subheadline)
                                .fontWeight(.medium)
                                .foregroundColor(.appBlue)
                        }

                        LocationSearchField(
                            locationName: $placeName,
                            latitude: $locationLatitude,
                            longitude: $locationLongitude,
                            address: $locationAddress,
                            placeholder: "Search for a place",
                            modelContext: modelContext
                        )
                    }

                    // Address Display (auto-populated, read-only)
                    if let address = locationAddress, !address.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 8) {
                                Image(systemName: "mappin.and.ellipse")
                                    .foregroundColor(.appBlue)
                                    .frame(width: 20)
                                Text("Address")
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                    .foregroundColor(.appBlue)
                            }

                            Text(address)
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                                .padding()
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.appBlue.opacity(0.05))
                                .cornerRadius(12)
                        }
                    }

                    // Notes (Optional)
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            Image(systemName: "note.text")
                                .foregroundColor(.appBlue)
                                .frame(width: 20)
                            Text("Notes (Optional)")
                                .font(.subheadline)
                                .fontWeight(.medium)
                                .foregroundColor(.appBlue)
                        }

                        TextEditor(text: $notes)
                            .frame(height: 100)
                            .padding(8)
                            .background(Color.white)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(Color.gray.opacity(0.2), lineWidth: 1)
                            )
                            .cornerRadius(12)
                    }

                    // Privacy notice
                    Text("Help us improve our service by sharing where you use this card. This information is anonymous and won't include any card details.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 4)

                    // Submit button
                    Button(action: submitPlace) {
                        HStack {
                            Spacer()
                            if isSubmitting {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle())
                                    .tint(.white)
                            } else {
                                Text("Add Place")
                                    .fontWeight(.semibold)
                                    .foregroundColor(.white)
                            }
                            Spacer()
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(placeName.isEmpty || isSubmitting ? Color.gray.opacity(0.3) : Color.appBlue)
                        .cornerRadius(12)
                    }
                    .disabled(placeName.isEmpty || isSubmitting)
                }
                .padding()
            }
            .background(Color.appBackground.ignoresSafeArea())
            .navigationTitle("Add Place")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
            .alert("Error", isPresented: $showError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage)
            }
            .alert("Success", isPresented: $showSuccess) {
                Button("OK", role: .cancel) {
                    onPlaceAdded(
                        AddedPlaceInfo(
                            name: placeName,
                            latitude: locationLatitude,
                            longitude: locationLongitude,
                            address: locationAddress
                        )
                    )
                    dismiss()
                }
            } message: {
                Text("Place added successfully. Thank you for contributing!")
            }
        }
    }

    private func submitPlace() {
        guard !placeName.isEmpty else { return }

        isSubmitting = true

        Task {
            var reportedToServer = false

            if let client = apiClient {
                do {
                    let serverCardId = try await CardServerSync.ensureServerCardId(
                        card: card,
                        apiClient: client,
                        keychainService: keychainService
                    )
                    _ = try await client.reportCardLocation(
                        cardId: serverCardId,
                        locationName: placeName,
                        address: locationAddress,
                        latitude: locationLatitude,
                        longitude: locationLongitude,
                        notes: notes.isEmpty ? nil : notes,
                        source: "add_place"
                    )
                    reportedToServer = true
                    await MainActor.run {
                        _ = PersistenceHelper.save(modelContext, label: "CardDetailView.serverCardId")
                    }
                } catch {
                    print("⚠️ Location report failed (saved locally): \(error)")
                }
            }

            await MainActor.run {
                isSubmitting = false
                if reportedToServer || apiClient == nil {
                    showSuccess = true
                } else {
                    // Still add locally when offline / unauthorized
                    showSuccess = true
                }
            }
        }
    }
}

struct DetailInfoRow: View {
    let label: String
    let value: String
    var valueColor: Color = .primary
    
    var body: some View {
        HStack {
            Text(label)
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .foregroundColor(valueColor)
                .fontWeight(.medium)
        }
    }
}

#Preview {
    NavigationStack {
        CardDetailView(card: CardModel(
            userId: "test",
            name: "Test Card",
            barcodeType: .qr,
            payloadEncrypted: Data()
        ))
    }
}
