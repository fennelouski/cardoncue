import SwiftUI
import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let root = ShareAttachmentView(importImage: { [weak self] completion in
            self?.storeImage(completion: completion)
        }, close: { [weak self] done in
            if done {
                self?.extensionContext?.completeRequest(returningItems: nil)
            } else {
                self?.extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
            }
        })
        let host = UIHostingController(rootView: root)
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        host.didMove(toParent: self)
    }

    private func storeImage(completion: @escaping (Result<Void, Error>) -> Void) {
        let providers = ((extensionContext?.inputItems as? [NSExtensionItem]) ?? [])
            .flatMap { $0.attachments ?? [] }
            .filter { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }
        guard providers.count == 1, let provider = providers.first else {
            completion(.failure(SharedCardInbox.InboxError.invalidImage))
            return
        }
        provider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { url, _ in
            let result = Result<Void, Error> {
                guard let url else { throw SharedCardInbox.InboxError.invalidImage }
                _ = try SharedCardInbox.system().stage(attachment: url)
            }
            DispatchQueue.main.async { completion(result) }
        }
    }
}

private struct ShareAttachmentView: View {
    let importImage: (@escaping (Result<Void, Error>) -> Void) -> Void
    let close: (Bool) -> Void
    @State private var writing = false
    @State private var saved = false
    @State private var error: String?

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: saved ? "checkmark.circle.fill" : "creditcard")
                .font(.largeTitle).accessibilityHidden(true)
            Text("CardOnCue").font(.headline)
            Text(saved ? "Open CardOnCue to review and save the card." : "Keep this image on this device for review in CardOnCue.")
                .multilineTextAlignment(.center)
            if let error { Text(error).foregroundStyle(.secondary) }
            if writing { ProgressView().accessibilityLabel("Saving image") }
            HStack {
                if !saved { Button("Cancel", role: .cancel) { close(false) }.disabled(writing) }
                Button(saved ? "Done" : "Add to CardOnCue") {
                    if saved { close(true); return }
                    writing = true
                    error = nil
                    importImage { result in
                        writing = false
                        switch result {
                        case .success: saved = true
                        case .failure(let failure): error = failure.localizedDescription
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(writing)
            }
        }
        .padding(30)
    }
}
