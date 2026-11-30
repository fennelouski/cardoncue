import SwiftUI
import SwiftData

// MARK: - Sort & Group options

enum CardSortOption: String, CaseIterable, Identifiable {
    case recentlyAdded, nameAtoZ, expiringSoon, recentlyUsed
    var id: String { rawValue }
    var label: String {
        switch self {
        case .recentlyAdded: return NSLocalizedString("sort_recently_added", value: "Recently Added", comment: "Sort option")
        case .nameAtoZ:      return NSLocalizedString("sort_name", value: "Name (A–Z)", comment: "Sort option")
        case .expiringSoon:  return NSLocalizedString("sort_expiring", value: "Expiring Soon", comment: "Sort option")
        case .recentlyUsed:  return NSLocalizedString("sort_recently_used", value: "Recently Used", comment: "Sort option")
        }
    }
}

enum CardGroupOption: String, CaseIterable, Identifiable {
    case brand, category, none
    var id: String { rawValue }
    var label: String {
        switch self {
        case .brand:    return NSLocalizedString("group_brand", value: "Brand", comment: "Group option")
        case .category: return NSLocalizedString("group_category", value: "Category", comment: "Group option")
        case .none:     return NSLocalizedString("group_none", value: "None", comment: "Group option")
        }
    }
}

/// How the main collection is rendered. `list` and multi-column choices are
/// only meaningful in a regular horizontal size class; compact width always
/// falls back to a single-column masonry grid.
enum CardLayoutStyle: String, CaseIterable, Identifiable {
    case grid, list
    var id: String { rawValue }
    var label: String {
        switch self {
        case .grid: return NSLocalizedString("layout_grid", value: "Grid", comment: "Layout option")
        case .list: return NSLocalizedString("layout_list", value: "List", comment: "Layout option")
        }
    }
    var symbol: String {
        switch self {
        case .grid: return "square.grid.2x2"
        case .list: return "list.bullet"
        }
    }
}

struct CardListView: View {
    @ObservedObject private var catalog = CardCueBrandCatalog.shared
    @Environment(\.modelContext) private var modelContext
    @Query(filter: #Predicate<CardModel> { card in
        card.archivedAt == nil
    }, sort: \CardModel.createdAt, order: .reverse)
    private var cards: [CardModel]

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Binding var requestFirstCard: AddCardMethod?
    var isRestoringCards = false
    var cloudWarning = false
    var onSettings: () -> Void = {}

    @StateObject private var cameraPermission = CameraPermissionManager()
    @State private var showingMethodPicker = false
    @State private var pendingMethod: AddCardMethod?
    @State private var activeMethod: AddCardMethod?
    @State private var newlySavedCard: CardModel?
    @State private var showSavedCard = false
    @State private var notificationCard: CardModel?
    @State private var query = ""
    @State private var showingArchivedCards = false

    @AppStorage("cardSortOption") private var sortOption: CardSortOption = .recentlyAdded
    @AppStorage("cardGroupOption") private var groupOption: CardGroupOption = .brand

    // Layout preferences. `layoutStyle` toggles list vs. masonry grid (regular
    // width only). `gridColumns` is the user's chosen masonry column count;
    // 0 means "Auto" (derive from width). Both are ignored in compact width,
    // which is always forced to a single-column masonry grid.
    @AppStorage("cardLayoutStyle") private var layoutStyle: CardLayoutStyle = .grid
    @AppStorage("cardGridColumns") private var gridColumns: Int = 0

    /// iPad, or a large iPhone in landscape — where multi-column / list are allowed.
    private var isRegularWidth: Bool { horizontalSizeClass == .regular }

    /// Effective style: compact width can never be a list.
    private var effectiveLayoutStyle: CardLayoutStyle {
        isRegularWidth ? layoutStyle : .grid
    }

    /// Column count passed to `MasonryLayout`. Compact width is always a single
    /// column; in regular width `nil` lets the layout auto-derive from width.
    private var masonryColumns: Int? {
        guard isRegularWidth else { return 1 }
        return gridColumns == 0 ? nil : min(4, max(1, gridColumns))
    }

    private var isCameraAvailable: Bool {
        cameraPermission.isCameraAvailable && cameraPermission.permissionStatus != .unavailable
    }

    private var otherLabel: String {
        NSLocalizedString("group_other", value: "Other", comment: "Fallback group name")
    }

    // MARK: Sorting

    private func sortedCards(_ cards: [CardModel]) -> [CardModel] {
        switch sortOption {
        case .recentlyAdded:
            return cards.sorted { $0.createdAt > $1.createdAt }
        case .nameAtoZ:
            return cards.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .expiringSoon:
            return cards.sorted { lhs, rhs in
                switch (lhs.validTo, rhs.validTo) {
                case let (l?, r?): return l < r
                case (_?, nil):    return true
                case (nil, _?):    return false
                case (nil, nil):   return lhs.createdAt > rhs.createdAt
                }
            }
        case .recentlyUsed:
            return cards.sorted { lhs, rhs in
                switch (lhs.usedAt, rhs.usedAt) {
                case let (l?, r?): return l > r
                case (_?, nil):    return true
                case (nil, _?):    return false
                case (nil, nil):   return lhs.createdAt > rhs.createdAt
                }
            }
        }
    }

    // MARK: Grouping

    // Grouped, sorted cards honoring the selected sort + group options.
    // Group order is stable (alphabetical, "Other" last); within-group order
    // follows the chosen sort.
    private var groupedCards: [(key: String, title: String, cards: [CardModel])] {
        let matchingCards = cards.filter {
            query.isEmpty || $0.name.localizedStandardContains(query) ||
                $0.tags.contains { $0.localizedStandardContains(query) } ||
                ($0.cueBrandStyle?.displayName.localizedStandardContains(query) ?? false)
        }
        let sorted = sortedCards(matchingCards)
        switch groupOption {
        case .none:
            return sorted.isEmpty ? [] : [(key: "all", title: "", cards: sorted)]
        case .brand:
            return brandGroups(sorted)
        case .category:
            return categoryGroups(sorted)
        }
    }

    private func brandGroups(_ sorted: [CardModel]) -> [(key: String, title: String, cards: [CardModel])] {
        let grouped = Dictionary(grouping: sorted) { card in
            libraryBrandKey(for: card)
        }
        var groups = grouped.map { (key, cards) -> (key: String, title: String, cards: [CardModel]) in
            let title = cards.first.map(libraryBrandName(for:)) ?? otherLabel
            return (key, title, cards)
        }
        groups.sort { lhs, rhs in
            if lhs.title == otherLabel { return false }
            if rhs.title == otherLabel { return true }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
        return groups
    }

    private func libraryBrandKey(for card: CardModel) -> String {
        if let style = card.cueBrandStyle { return "cue:" + style.merchantID }
        if let networkID = card.metadata["networkId"], !networkID.isEmpty { return networkID }
        if let networkID = card.networkIds.first, !networkID.isEmpty { return networkID }
        return libraryBrandName(for: card).lowercased()
    }

    private func branchHintCandidates(for card: CardModel) -> String? {
        // These passes should not read as tied to a particular street address.
        switch card.cueBrandStyle?.merchantID {
        case "elitch-gardens", "chuck-e-cheese": return nil
        default: break
        }
        guard let raw = card.locationName?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        let pieces = raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        let brandName = libraryBrandName(for: card)
        let label = pieces.first ?? raw
        let firstDistinct = label.localizedCaseInsensitiveCompare(brandName) == .orderedSame
            ? pieces.dropFirst().first : label
        guard let firstDistinct, !firstDistinct.isEmpty, firstDistinct.count <= 32 else { return nil }
        return firstDistinct
    }

    private var branchHints: [String: String] {
        let candidates = cards.compactMap { card -> (brand: String, id: String, label: String)? in
            guard let label = branchHintCandidates(for: card) else { return nil }
            return (libraryBrandKey(for: card), card.id, label)
        }
        return Dictionary(grouping: candidates, by: \.brand).values.reduce(into: [:]) { result, entries in
            guard Set(entries.map { $0.label.lowercased() }).count > 1 else { return }
            for entry in entries { result[entry.id] = entry.label }
        }
    }

    private func libraryBrandName(for card: CardModel) -> String {
        if let style = card.cueBrandStyle { return style.displayName }
        if let explicit = card.metadata["brandName"], !explicit.isEmpty,
           !explicit.contains(",") {
            return explicit
        }
        // Grouping by brand is not grouping by street address.
        let title = CardModel.extractBrandName(from: card.name, locationName: nil)
        return title == "Other" ? otherLabel : title
    }

    private func categoryGroups(_ sorted: [CardModel]) -> [(key: String, title: String, cards: [CardModel])] {
        let other = otherLabel
        let grouped = Dictionary(grouping: sorted) { $0.categories.first?.label ?? other }
        var groups = grouped.map { (label, cards) -> (key: String, title: String, cards: [CardModel]) in
            (label, label, cards)
        }
        groups.sort { lhs, rhs in
            if lhs.title == other { return false }
            if rhs.title == other { return true }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
        return groups
    }

    @ObservedObject private var branches = BranchSuggestionController.shared
    @State private var reviewBranch: BranchSuggestionController.Suggestion?

    @ViewBuilder
    private var branchSuggestionBanner: some View {
        if let offer = branches.suggestion,
           cards.contains(where: { $0.id == offer.cardID }) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Save a nearby branch?").font(.headline)
                Text("You recently showed a card. Review the location before saving it privately.").font(.caption)
                HStack {
                    Button("Review") { reviewBranch = offer }.buttonStyle(.borderedProminent)
                    Button("Later") { branches.snooze() }
                    Button("Dismiss") { branches.dismiss() }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial)
        }
    }

    private var canScan: Bool {
        isCameraAvailable && cameraPermission.permissionStatus != .denied
            && cameraPermission.permissionStatus != .restricted
    }

    var body: some View {
        NavigationStack {
            ZStack {
                if cards.isEmpty {
                    Color(uiColor: .systemBackground).ignoresSafeArea()
                } else {
                    AnimatedGradientBackground().accessibilityHidden(true)
                }

                Group {
                    if cards.isEmpty {
                        Group {
                            if isRestoringCards {
                                ProgressView().accessibilityLabel("Loading cards")
                            } else {
                                CardCueEmptyState(kind: .library, title: "Room for your first card.",
                                                  message: "Scan one, pick a photo, or type the number.",
                                                  button: "Add a card", action: { showingMethodPicker = true })
                            }
                        }
                        .navigationTitle("Cards")
                        .toolbar {
                            ToolbarItem(placement: .navigationBarLeading) {
                                Button("Archived cards", systemImage: "archivebox") { showingArchivedCards = true }
                            }
                        }
                    } else {
                        Group {
                            if groupedCards.isEmpty {
                                CardCueEmptyState(kind: .search, title: "No cards match.",
                                                  message: "Try a merchant name or clear the search.",
                                                  button: "Clear search", action: { query = "" })
                            } else {
                                cardGrid
                            }
                        }
                            .searchable(text: $query, prompt: "Find a card")
                            .navigationTitle(NSLocalizedString("my_cards", comment: "My Cards navigation title"))
                            .navigationBarTitleDisplayMode(.large)
                            .toolbar {
                                if isRegularWidth {
                                    ToolbarItem(placement: .navigationBarTrailing) {
                                        layoutMenu
                                    }
                                }
                                ToolbarItem(placement: .navigationBarTrailing) {
                                    sortGroupMenu
                                }
                                ToolbarItem(placement: .navigationBarTrailing) {
                                    Button(action: { showingMethodPicker = true }) {
                                        CueLivingAddGlyph()
                                    }
                                    .accessibilityLabel("Add a card")
                                    .accessibilityIdentifier("cards.add")
                                }
                                ToolbarItem(placement: .navigationBarLeading) {
                                    Button(action: { showingArchivedCards = true }) {
                                        Image(systemName: "archivebox")
                                            .foregroundColor(.secondary)
                                    }
                                }
                            }
                            .safeAreaInset(edge: .top, spacing: 0) { branchSuggestionBanner }
                            .onAppear { branches.setBrowsing(true) }
                            .onDisappear { branches.setBrowsing(false) }
                            .sheet(item: $reviewBranch) { offer in
                                if let card = cards.first(where: { $0.id == offer.cardID }) {
                                    NavigationStack {
                                        UserProvidedCardLocationView(
                                            card: card, didFinish: {
                                                reviewBranch = nil
                                                branches.dismiss()
                                            }, firstOffer: false, suggestedPin: offer.candidate.pin,
                                            suggestedMerchant: offer.candidate.merchant
                                        )
                                        .environmentObject(GeofenceManager.shared)
                                    }
                                }
                            }
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: onSettings) {
                        HStack(spacing: 6) {
                            if cloudWarning {
                                Image(systemName: "exclamationmark.icloud")
                                    .foregroundStyle(.secondary)
                            }
                            Image(systemName: "gearshape")
                        }
                    }
                    .accessibilityLabel(cloudWarning ? "Settings, iCloud needs attention" : "Settings")
                    .accessibilityIdentifier("cards.settings")
                }
            }
            .onChange(of: requestFirstCard, initial: true) { _, requested in
                guard let requested else { return }
                requestFirstCard = nil
                activeMethod = requested
            }
            .sheet(isPresented: $showingMethodPicker, onDismiss: {
                activeMethod = pendingMethod
                pendingMethod = nil
            }) {
                FirstCardMethodPicker(canScan: canScan) { method in
                    pendingMethod = method
                    showingMethodPicker = false
                }
            }
            .sheet(item: $activeMethod, onDismiss: {
                showSavedCard = newlySavedCard != nil
            }) { method in
                AddCardSwipeableView(canScan: canScan, initialMethod: method)
                    .environment(\.onCueCardSaved, { card in
                        newlySavedCard = card
                        activeMethod = nil
                    })
                    .presentationDragIndicator(.visible)
            }
            .navigationDestination(item: $notificationCard) { card in
                CardDetailView(card: card)
            }
            .navigationDestination(isPresented: $showSavedCard) {
                if let card = newlySavedCard {
                    CardDetailView(card: card, justSaved: true)
                }
            }
            .onChange(of: showSavedCard) { _, presented in
                if !presented { newlySavedCard = nil }
            }
            .sheet(isPresented: $showingArchivedCards) {
                ArchivedCardsView()
            }
        }
        .onAppear {
            GeofenceManager.shared.syncCardsToWatch()
            if let id = AppDelegate.shared?.pendingCardId { openNotificationCard(id: id) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("OpenCardFromNotification"))) { note in
            if let id = note.userInfo?["cardId"] as? String { openNotificationCard(id: id) }
        }
        .onChange(of: cards.map(\.updatedAt)) {
            GeofenceManager.shared.syncCardsToWatch()
            GeofenceManager.shared.refreshAfterReminderEdit()
            if let id = AppDelegate.shared?.pendingCardId { openNotificationCard(id: id) }
        }
    }

    private var sortGroupMenu: some View {
        Menu {
            Picker(NSLocalizedString("sort_by", value: "Sort By", comment: "Sort menu title"), selection: $sortOption) {
                ForEach(CardSortOption.allCases) { option in
                    Text(option.label).tag(option)
                }
            }
            Picker(NSLocalizedString("group_by", value: "Group By", comment: "Group menu title"), selection: $groupOption) {
                ForEach(CardGroupOption.allCases) { option in
                    Text(option.label).tag(option)
                }
            }
        } label: {
            Image(systemName: "line.3.horizontal.decrease.circle")
                .foregroundColor(.appPrimary)
        }
    }

    // Layout switcher — only shown in regular width (see toolbar gating). Lets
    // the user pick list vs. masonry grid and, for the grid, a column count.
    private var layoutMenu: some View {
        Menu {
            Picker(NSLocalizedString("layout", value: "Layout", comment: "Layout menu title"), selection: $layoutStyle) {
                ForEach(CardLayoutStyle.allCases) { style in
                    Label(style.label, systemImage: style.symbol).tag(style)
                }
            }
            if effectiveLayoutStyle == .grid {
                Picker(NSLocalizedString("columns", value: "Columns", comment: "Column count menu title"), selection: $gridColumns) {
                    Text(NSLocalizedString("columns_auto", value: "Auto", comment: "Automatic column count")).tag(0)
                    ForEach(1...4, id: \.self) { count in
                        Text("\(count)").tag(count)
                    }
                }
            }
        } label: {
            Image(systemName: effectiveLayoutStyle.symbol)
                .foregroundColor(.appPrimary)
        }
    }

    private var cardGrid: some View {
        let hints = branchHints
        let roomy = !isRegularWidth && cards.count <= 4
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                ForEach(groupedCards, id: \.key) { group in
                    if groupOption == .brand, group.title != otherLabel,
                       let style = group.cards.first?.cueBrandStyle {
                        issuerWallet(title: group.title, brand: style, cards: group.cards, hints: hints, roomy: roomy)
                            .padding(.horizontal)
                    } else {
                        VStack(alignment: .leading, spacing: 9) {
                            if !group.title.isEmpty {
                                BrandSectionHeader(brandName: group.title, cardCount: group.cards.count)
                                    .padding(.horizontal)
                            }
                            if effectiveLayoutStyle == .list {
                                VStack(spacing: 10) {
                                    ForEach(group.cards) { card in
                                        NavigationLink(destination: CardDetailView(card: card)) {
                                            CardRowView(card: card, locationHint: hints[card.id]) { archive(card) }
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal)
                            } else {
                                MasonryLayout(columns: masonryColumns, spacing: 12) {
                                    ForEach(group.cards) { card in
                                        NavigationLink(destination: CardDetailView(card: card)) {
                                            CardCellView(card: card, roomy: roomy, locationHint: hints[card.id]) { archive(card) }
                                        }
                                        .buttonStyle(CueLibraryPressStyle())
                                    }
                                }
                                .padding(.horizontal)
                            }
                        }
                    }
                }
            }
            .padding(.vertical)
        }
    }

    private func issuerWallet(title: String, brand: CardCueBrandStyle, cards: [CardModel],
                              hints: [String: String], roomy: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            CueIssuerHeading(brand: brand, title: title, count: cards.count, roomy: roomy)
                .padding(.horizontal, 16)
                .padding(.vertical, roomy ? 15 : 11)

            ForEach(cards) { card in
                Divider().overlay(.white.opacity(0.2)).padding(.horizontal, 16)
                NavigationLink {
                    CardDetailView(card: card)
                } label: {
                    CueIssuerPassRow(card: card, brand: brand, locationHint: hints[card.id], roomy: roomy)
                }
                .buttonStyle(CueLibraryPressStyle())
                .contextMenu {
                    Button(role: .destructive) { archive(card) } label: {
                        Label(NSLocalizedString("archive", value: "Archive", comment: "Archive card action"),
                              systemImage: "archivebox")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { CuePassArtwork(brand: brand, includesWatermark: false) }
        .clipShape(.rect(cornerRadius: 16))
    }

    private func openNotificationCard(id: String) {
        guard let card = cards.first(where: { $0.id == id }) else { return }
        AppDelegate.shared?.clearPendingAction()
        showingMethodPicker = false
        activeMethod = nil
        notificationCard = card
    }

    private func archive(_ card: CardModel) {
        // Soft delete - set archivedAt instead of actually deleting
        card.archivedAt = Date()
        card.updatedAt = Date()
        PersistenceHelper.save(modelContext, label: "CardListView.archive")
    }
}

private struct CueLibraryPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .opacity(configuration.isPressed ? 0.91 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

// MARK: - Card Row (list layout)

/// Compact single-line-per-card row used by the iPad "List" layout. Mirrors the
/// data shown by `CardCellView` but in a horizontal, list-friendly arrangement.
struct CardRowView: View {
    @ObservedObject private var catalog = CardCueBrandCatalog.shared
    let card: CardModel
    var locationHint: String? = nil
    var onArchive: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            CueCardMark(card: card, size: 44)

            VStack(alignment: .leading, spacing: 2) {
                Text(card.name)
                    .font(card.cueBrandStyle?.titleFont(.headline) ?? .headline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                ForEach(Array([card.cardholderName, locationHint].compactMap { $0 }.enumerated()), id: \.offset) { _, label in
                    Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }

                if let expiryInfo = card.expiryInfo {
                    Text(expiryInfo)
                        .font(.caption)
                        .foregroundColor(card.isExpired ? .red : .appGreen)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            trailingBadges
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(
                    LinearGradient(
                        colors: [card.themeTint.opacity(0.20), card.themeTint.opacity(0.04)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .background(RoundedRectangle(cornerRadius: 16).fill(Color.appBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(card.themeTint.opacity(0.30), lineWidth: 1)
        )
        .contextMenu {
            Button(role: .destructive, action: onArchive) {
                Label(
                    NSLocalizedString("archive", value: "Archive", comment: "Archive card action"),
                    systemImage: "archivebox"
                )
            }
        }
    }

    private var trailingBadges: some View {
        HStack(spacing: 5) {
            ForEach(Array(card.categories.prefix(3)), id: \.self) { category in
                Image(systemName: category.sfSymbol)
                    .font(.system(size: 11))
                    .foregroundColor(category.tint)
            }

            if card.isExpired {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(.red)
                    .font(.system(size: 14))
            } else if card.oneTime && card.usedAt != nil {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.appGreen)
                    .font(.system(size: 14))
            }
        }
    }


}

// MARK: - Brand Section Header
struct BrandSectionHeader: View {
    let brandName: String
    let cardCount: Int

    var body: some View {
        HStack(spacing: 8) {
            Text(brandName)
                .font(.headline)
                .foregroundStyle(.primary)
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 4)

            Text(cardCount, format: .number)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityLabel(Text("\(cardCount) cards"))
        }
    }
}

#Preview {
    do {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: CardModel.self, configurations: config)

        return CardListView(requestFirstCard: .constant(nil))
            .modelContainer(container)
    } catch {
        return Text("Failed to create preview: \(error.localizedDescription)")
    }
}
