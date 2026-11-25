import SwiftData
import SwiftUI

struct CompanionLibraryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \CardModel.name) private var cards: [CardModel]
    @State private var selection: PersistentIdentifier?
    @State private var query = ""
    @State private var showArchived = false
    @State private var editor: Editor?
    @State private var saveError = false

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
                    Label(card.name, systemImage: "creditcard").tag(card.persistentModelID)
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
            }
        } detail: {
            if let card = filtered.first(where: { $0.persistentModelID == selection }) {
                CompanionCardDetail(card: card, keychain: keychain,
                                    edit: { code in editor = Editor(card: card, draft: CompanionCardDraft(card: card, readableCode: code)) },
                                    archive: { archive(card) })
                    .id(card.persistentModelID)
            } else {
                ContentUnavailableView("No card selected", systemImage: "creditcard",
                                       description: Text("Choose a card, or add one to this device."))
            }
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
