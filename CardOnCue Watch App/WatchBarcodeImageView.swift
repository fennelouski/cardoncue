import SwiftUI
import CoreGraphics
#if os(watchOS)
import WatchKit
#endif

struct WatchBarcodeImageView: View {
    let payload: String
    let barcodeType: String
    let brightness: Double
    
    @State private var barcodeImage: CGImage?
    @State private var completed: WatchRenderKey?
    private var request: WatchRenderKey { WatchRenderKey(payload: payload, format: barcodeType) }
    @State private var error: String?
    
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                // White background for barcode scanning with subtle gradient
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [Color.white, Color.white.opacity(0.98)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .cornerRadius(8)
                
                if completed != request {
                    VStack(spacing: 8) {
                        ProgressView()
                            .progressViewStyle(.circular)
                            .tint(.watchPrimary)
                            .scaleEffect(0.9)
                        Text("Generating...")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                } else if let image = barcodeImage {
                    Image(decorative: image, scale: 1.0)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .padding(10)
                        .brightness(brightness - 1.0)
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.95)),
                            removal: .opacity
                        ))
                } else if let error = error {
                    VStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 20))
                            .foregroundColor(.orange)
                        Text(error)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.primary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(12)
                }
            }
        }
        .task(id: request) {
            let current = request
            let code = payload
            let format = BarcodeType(rawValue: barcodeType)
            let image = await Task.detached(priority: .userInitiated) { () -> CGImage? in
                guard let format else { return nil }
                return try? WatchBarcodeRenderer.shared.render(payload: code, type: format,
                                                              size: CGSize(width: 250, height: 250))
            }.value
            guard !Task.isCancelled else { return }
            barcodeImage = image
            error = image == nil ? String(localized: "Unable to generate barcode") : nil
            completed = current
        }
    }
}
