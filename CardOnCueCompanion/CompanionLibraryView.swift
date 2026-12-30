import SwiftData
import SwiftUI

struct CompanionLibraryView: View {
    @ObservedObject private var catalog = CardCueBrandCatalog.shared
    @Environment(\.modelContext) private var context
    @Query(sort: \CardModel.name) private var cards: [CardModel]
    @State private var selection: PersistentIdentifier?
    @State private var query = ""
    @State private var showArchived = false
    @State private var editor: Editor?
    @State private var saveError = false
    var cloudActivity: CardCloudSync.Activity
    var syncAvailable: Bool
    @Binding var syncEnabled: Bool
    @State private var showingSettings = false
    private var isRestoringCards: Bool { syncAvailable && syncEnabled && cloudActivity == .idle }

    private let keychain = KeychainService()

    private struct Editor: Identifiable {
        let id = UUID()
        let card: CardModel?
        let draft: CompanionCardDraft
    }

    private var filtered: [CardModel] {
        cards.filter {
            ($0.archivedAt != nil) == showArchived &&
            (query.isEmpty || $0.name.localizedStandardContains(query) || $0.tags.contains { $0.localizedStandardContains(query) })
        }
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                ForEach(filtered) { card in
                    HStack(spacing: 8) {
                        CardCueMerchantGlyph(source: .card(card), size: 26)
                        Text(card.name).font(card.cueBrandStyle?.titleFont(.body) ?? .body)
                    }
                    .tag(card.persistentModelID)
                }
            }
            .navigationTitle("Cards")
            .searchable(text: $query, prompt: "Find a card")
            .safeAreaInset(edge: .bottom) {
                Toggle("Archived", isOn: $showArchived).padding()
            }
            .toolbar {
                Button {
                    editor = Editor(card: nil, draft: CompanionCardDraft())
                } label: {
                    Label("Add Card", systemImage: "plus")
                }
                .keyboardShortcut("n", modifiers: .command)
                Button { showingSettings = true } label: {
                    HStack(spacing: 6) {
                        if syncAvailable && syncEnabled && cloudActivity.needsAttention {
                            Image(systemName: "exclamationmark.icloud").foregroundStyle(.secondary)
                        }
                        Image(systemName: "gearshape")
                    }
                }
                .accessibilityLabel("Settings")
            }
        } detail: {
            if let card = filtered.first(where: { $0.persistentModelID == selection }) {
                CompanionCardDetail(card: card, keychain: keychain,
                                    edit: { code in editor = Editor(card: card, draft: CompanionCardDraft(card: card, readableCode: code)) },
                                    archive: { archive(card) })
                    .id(card.persistentModelID)
            } else if isRestoringCards && cards.isEmpty {
                ProgressView().accessibilityLabel("Loading cards")
            } else if filtered.isEmpty && !query.isEmpty {
                CardCueEmptyState(kind: .search, title: "No cards match.",
                                  message: "Try a merchant name or clear the search.",
                                  button: "Clear search", action: { query = "" })
            } else if filtered.isEmpty && showArchived {
                CardCueEmptyState(kind: .archive, title: "Nothing tucked away.",
                                  message: "Archived cards will show up here.",
                                  button: "Back to cards", action: { showArchived = false })
            } else if filtered.isEmpty {
                CardCueEmptyState(kind: .library, title: "Room for your first card.",
                                  button: "Add a card", action: {
                                      editor = Editor(card: nil, draft: CompanionCardDraft())
                                  })
            } else {
                ContentUnavailableView("Choose a card", systemImage: "creditcard")
            }
        }
        .sheet(isPresented: $showingSettings) {
            NavigationStack {
                Form {
                    NavigationLink {
                        CardCueSyncSettings(activity: cloudActivity, available: syncAvailable, enabled: $syncEnabled)
                    } label: {
                        Label("iCloud", systemImage: "icloud")
                    }
                }
                .navigationTitle("Settings")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { showingSettings = false }
                    }
                }
            }
            #if os(macOS)
            .frame(minWidth: 390, minHeight: 260)
            #endif
        }
        .sheet(item: $editor) { item in
            CompanionCardEditor(draft: item.draft, card: item.card, keychain: keychain) { card in
                showArchived = card.archivedAt != nil
                query = ""
                selection = card.persistentModelID
            }
        }
        .alert("Couldn’t save the card", isPresented: $saveError) {
            Button("OK", role: .cancel) {}
        }
    }

    private func archive(_ card: CardModel) {
        card.archivedAt = card.archivedAt == nil ? Date() : nil
        card.updatedAt = Date()
        do {
            try context.save()
            showArchived = card.archivedAt != nil
        } catch {
            context.rollback()
            saveError = true
        }
    }
}

private struct CompanionCardDetail: View {
    @ObservedObject private var catalog = CardCueBrandCatalog.shared
    let card: CardModel
    let keychain: KeychainService
    let edit: (String?) -> Void
    let archive: () -> Void

    private var code: String? {
        guard let key = try? keychain.getMasterKey() else { return nil }
        return try? card.decryptPayload(masterKey: key)
    }

    var body: some View {
        Form {
            if let style = card.cueBrandStyle {
                HStack(spacing: 12) {
                    CardCueMerchantGlyph(source: .card(card), size: 45)
                    Text(card.name).font(style.titleFont(.title2)).accessibilityAddTraits(.isHeader)
                }
            }
            Section("Identifiers") {
                if let code, !code.isEmpty {
                    CardCopyField(label: "Card code", value: code)
                } else if !card.payloadEncrypted.isEmpty {
                    Label("Card code unavailable on this device", systemImage: "lock")
                }
                ForEach(CardIdentifierField.savedFields(in: card.metadata)) { field in
                    CardCopyField(label: field.label, value: field.value)
                }
            }

            if !card.tags.isEmpty || !((card.metadata["note"] ?? "").isEmpty) {
                Section("Details") {
                    if !card.tags.isEmpty { LabeledContent("Tags", value: card.tags.joined(separator: ", ")) }
                    if let note = card.metadata["note"], !note.isEmpty { LabeledContent("Notes", value: note) }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(card.name)
        .toolbar {
            Button { edit(code) } label: { Label("Edit", systemImage: "pencil") }
            Button(action: archive) {
                Label(card.archivedAt == nil ? "Archive Card" : "Restore Card",
                      systemImage: card.archivedAt == nil ? "archivebox" : "arrow.uturn.backward")
            }
        }
    }
}

private struct CompanionCardEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State var draft: CompanionCardDraft
    let card: CardModel?
    let keychain: KeychainService
    let saved: (CardModel) -> Void
    @State private var saveError = false
    var isRestoringCards = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Card") {
                    TextField("Card name", text: $draft.name)
                    if draft.canEditCode {
                        TextField("Card code", text: $draft.code)
                        Picker("Barcode format", selection: $draft.format) {
                            ForEach(BarcodeType.allCases, id: \.self) { type in
                                Text(type.displayName).tag(type)
                            }
                        }
                    } else {
                        Label("Card code unavailable on this device", systemImage: "lock")
                    }
                }
                Section("Identifiers") {
                    TextField("Membership number", text: $draft.membershipNumber)
                    TextField("Account number", text: $draft.accountNumber)
                    TextField("Member ID", text: $draft.memberID)
                    TextField("Card number", text: $draft.cardNumber)
                    SecureField("PIN", text: $draft.pin)
                }
                Section("Details") {
                    TextField("Tags (comma separated)", text: $draft.tags)
                    TextField("Notes", text: $draft.notes, axis: .vertical)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(card == nil ? "New Card" : "Edit Card")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        do {
                            let updated = try draft.save(in: context, editing: card) {
                                if let existing = try keychain.getMasterKey() { return existing }
                                // An existing encrypted store with a missing key is not reset.
                                let encryptedCards = try context.fetch(FetchDescriptor<CardModel>())
                                guard !encryptedCards.contains(where: { !$0.payloadEncrypted.isEmpty }) else {
                                    throw KeychainService.KeychainError.unexpectedData
                                }
                                return try keychain.generateAndStoreMasterKey()
                            }
                            saved(updated)
                            dismiss()
                        } catch {
                            saveError = true
                        }
                    }
                    .disabled(!draft.isValid)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 540)
        #endif
        .alert("Couldn’t save the card", isPresented: $saveError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("No cards were changed. Unlock this device and try again.")
        }
    }
}
