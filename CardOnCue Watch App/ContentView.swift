import SwiftUI

struct ContentView: View {
    @EnvironmentObject var notificationManager: WatchNotificationManager
    
    var body: some View {
        NavigationStack(path: $notificationManager.path) {
            Group {
                if notificationManager.cards.isEmpty {
                    ScrollView { EmptyStateView() }
                } else {
                    List(notificationManager.cards) { card in
                        NavigationLink(value: card.id) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(card.cardName)
                                    .font(.headline)
                                    .lineLimit(1)
                                HStack(spacing: 6) {
                                    Text(card.barcodeType.uppercased())
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                    if let locationName = card.locationName, !locationName.isEmpty {
                                        Text("• \(locationName)")
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                            }
                        }
                    }
                    .listStyle(.carousel)
                }
            }
            .navigationTitle("Cards")
            .navigationDestination(for: String.self) { cardId in
                if let card = notificationManager.cards.first(where: { $0.id == cardId }) {
                    BarcodeDisplayView(card: card)
                } else {
                    ScrollView { EmptyStateView() }
                }
            }
        }
    }
}

struct EmptyStateView: View {
    @State private var animateIcon = false
    @State private var animatePulse = false
    
    var body: some View {
        VStack(spacing: 12) {
            // Animated icon with improved design
            ZStack {
                // Outer pulse ring
                Circle()
                    .stroke(Color.watchPrimary.opacity(0.3), lineWidth: 2)
                    .frame(width: 70, height: 70)
                    .scaleEffect(animatePulse ? 1.2 : 1.0)
                    .opacity(animatePulse ? 0 : 1)
                
                // Middle ring
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.watchPrimary.opacity(0.2), Color.watchPrimary.opacity(0.05)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 64, height: 64)
                
                // Icon
                Image(systemName: "qrcode.viewfinder")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundColor(.watchPrimary)
                    .scaleEffect(animateIcon ? 1.05 : 1.0)
            }
            .onAppear {
                withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) {
                    animateIcon = true
                }
                withAnimation(.easeOut(duration: 2.0).repeatForever(autoreverses: false)) {
                    animatePulse = true
                }
            }
            
            VStack(spacing: 10) {
                Text("CardOnCue")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundColor(.primary)
                
                Text("Open CardOnCue on your iPhone to update your cards.")
                    .font(.system(size: 13, weight: .regular, design: .default))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
                    .lineSpacing(2)
            }
            
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
    }
}

