import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#else
import UIKit
#endif

struct CardIdentifierField: Identifiable {
    let id: String
    let label: LocalizedStringKey
    let value: String

    static func savedFields(in metadata: [String: String]) -> [Self] {
        let fields: [(String, LocalizedStringKey)] = [
            ("membershipNumber", "Membership number"),
            ("accountNumber", "Account number"),
            ("memberId", "Member ID"),
            ("cardNumber", "Card number"),
            ("pin", "PIN")
        ]
        return fields.compactMap { key, label in
            guard let value = metadata[key], !value.isEmpty else { return nil }
            return Self(id: key, label: label, value: value)
        }
    }
}

struct CardCopyField: View {
    let label: LocalizedStringKey
    let value: String
    @State private var copied = false
    @State private var confirmationTask: Task<Void, Never>?

    var body: some View {
        LabeledContent {
            HStack {
                Text(value).monospaced().textSelection(.enabled)
                Button {
                    copy()
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .accessibilityLabel(Text("Copy \(Text(label))"))
                .buttonStyle(.borderless)
            }
        } label: {
            Text(label)
        }
        .onDisappear { confirmationTask?.cancel() }
    }

    private func copy() {
        #if os(macOS)
        let board = NSPasteboard.general
        board.clearContents()
        guard board.setString(value, forType: .string) else { return }
        #else
        UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: value]],
            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)]
        )
        #endif
        copied = true
        AccessibilityNotification.Announcement(String(localized: "Copied")).post()
        confirmationTask?.cancel()
        confirmationTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { copied = false }
        }
    }
}
