import Foundation
import SwiftData
import UIKit

struct PhotoImportReviewItem: Identifiable {
    let id = UUID()
    let barcodePayload: String
    let barcodeType: BarcodeType
    let capturedImage: UIImage
    let boundingBox: CGRect?
    let analysis: CardScanAnalysis?
}

enum PhotoImportProcessingResult {
    case autoSaved
    case needsReview(PhotoImportReviewItem)
    case failed
}

enum PhotoImportService {
    static let autoSaveThreshold: Float = 0.85
    static let maxSelectionCount = 50

    @MainActor
    static func processAndSaveImage(
        _ image: UIImage,
        modelContext: ModelContext
    ) async -> PhotoImportProcessingResult {
        guard let barcode = await BarcodeQualityService.shared.detectBestBarcode(in: image) else {
            return .failed
        }

        var analysis: CardScanAnalysis?
        do {
            let ocrResult = try await VisionOCRService.shared.analyzeCardImage(image, includeBarcodes: false)
            let scan = await CardDataParser.shared.parseFromVisionOCR(ocrResult)
            analysis = scan
            let decision = await RapidSaveService.shared.evaluateSave(
                ocrResult: ocrResult,
                parsedData: scan.parsed,
                batchContext: nil,
                threshold: autoSaveThreshold
            )

            if decision.shouldAutoSave {
                try await performInstantSave(
                    barcode: barcode,
                    cardName: decision.suggestedName,
                    capturedImage: image,
                    analysis: scan,
                    modelContext: modelContext
                )
                return .autoSaved
            }
        } catch {
            // Keep a detected barcode available for review if OCR or saving fails.
        }

        return .needsReview(PhotoImportReviewItem(
            barcodePayload: barcode.payload,
            barcodeType: barcode.barcodeType,
            capturedImage: image,
            boundingBox: barcode.boundingBox,
            analysis: analysis
        ))
    }

    // Main actor-isolated: the ModelContext comes from the SwiftUI environment and, like the
    // CardModel it creates, is not Sendable — both must stay on the actor that owns them.
    @MainActor
    private static func performInstantSave(
        barcode: DetectedBarcodeData,
        cardName: String,
        capturedImage: UIImage,
        analysis: CardScanAnalysis,
        modelContext: ModelContext
    ) async throws {
        let keychainService = KeychainService()

        var masterKey = try keychainService.getMasterKey()
        if masterKey == nil {
            masterKey = try keychainService.generateAndStoreMasterKey()
        }

        guard let key = masterKey else {
            throw NSError(domain: "CardOnCue", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "Failed to get encryption key"
            ])
        }

        let card = try CardModel.createWithEncryptedPayload(
            userId: AppUser.id,
            name: cardName,
            barcodeType: barcode.barcodeType,
            payload: barcode.payload,
            masterKey: key,
            tags: [],
            validTo: nil,
            oneTime: false
        )

        if let location = analysis.parsed.suggestedLocations.first {
            card.locationName = location.name
            card.locationLatitude = location.coordinate?.latitude
            card.locationLongitude = location.coordinate?.longitude
            card.setMetadata(location.address, for: "locationAddress")
        }
        card.setMetadata(analysis.parsed.personName, for: "personName")
        card.setMetadata(analysis.parsed.cardName, for: "cueIssuerName")
        card.setMetadata(analysis.ocrData.segments.first { $0.type == .website }?.value, for: "websiteUrl")
        card.setOCRData(analysis.ocrData)
        card.setIcon(.sfSymbol((card.categories.first ?? .card).sfSymbol))
        card.barcodeBoundingBox = barcode.boundingBox

        let imageStorage = CardImageStorageService.shared
        if let originalURL = try? await imageStorage.saveImage(capturedImage, cardId: card.id, isProcessed: false) {
            card.originalImageURL = originalURL.lastPathComponent
        }

        modelContext.insert(card)
        guard PersistenceHelper.save(modelContext, label: "PhotoImportService.saveCard") else {
            imageStorage.deleteImages(for: card.id)
            modelContext.delete(card)
            throw CardCueSaveError()
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}
