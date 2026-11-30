import SwiftUI

struct OnboardingView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var focusTitle: Bool
    @State private var choosing = false
    let canScan: Bool
    let onChoose: (AddCardMethod) -> Void
    let onSkip: () -> Void

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: choosing ? 16 : 25) {
                    HStack {
                        if choosing {
                            Button {
                                changeStep(false)
                            } label: {
                                Label("Back", systemImage: "chevron.backward")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(minHeight: 44)
                            }
                            .accessibilityIdentifier("welcome.back")
                        } else {
                            Text("CardOnCue")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(minHeight: 44)
                        }
                        Spacer()
                    }

                    Spacer(minLength: 0)
                    CueJourneyCard(stage: choosing ? .methodPicker : .welcome, width: choosing ? 136 : 174)
                        .frame(height: choosing ? 144 : 211)
                    Spacer(minLength: 0)

                    Text(choosing ? LocalizedStringKey("Add a card") : LocalizedStringKey("Your cards, ready to scan."))
                        .font(.largeTitle.bold())
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($focusTitle)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentTransition(.opacity)

                    Group {
                        if choosing {
                            CueMethodOptions(canScan: canScan, select: onChoose)
                                .transition(.opacity)
                        } else {
                            VStack(spacing: 6) {
                                Button {
                                    changeStep(true)
                                } label: {
                                    Text("Add a card")
                                        .font(.headline)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(CardCueArt.cobalt)
                                .accessibilityIdentifier("welcome.addCard")

                                Button("Not now", action: onSkip)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .frame(minHeight: 44)
                                    .accessibilityIdentifier("welcome.notNow")
                            }
                            .transition(.opacity)
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 22)
                .frame(maxWidth: 420)
                .frame(minHeight: geometry.size.height)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
    }

    private func changeStep(_ showMethods: Bool) {
        if reduceMotion {
            choosing = showMethods
        } else {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) { choosing = showMethods }
        }
        focusTitle = true
    }
}

struct FirstCardMethodPicker: View {
    @Environment(\.dismiss) private var dismiss
    let canScan: Bool
    let select: (AddCardMethod) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    CueJourneyCard(stage: .methodPicker, width: 92)
                        .frame(height: 77)
                    CueMethodOptions(canScan: canScan, select: select)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            }
            .navigationTitle("Add a card")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDragIndicator(.visible)
        .presentationDetents([.height(canScan ? 368 : 314), .large])
    }
}

private struct CueMethodOptions: View {
    let canScan: Bool
    let select: (AddCardMethod) -> Void

    var body: some View {
        VStack(spacing: 8) {
            if canScan { row("Scan a card", icon: "viewfinder", method: .camera, tint: CardCueArt.cobalt, index: 0) }
            row("Choose a photo", icon: "photo.on.rectangle", method: .photo, tint: .teal, index: 1)
            row("Enter manually", icon: "keyboard", method: .manual, tint: .indigo, index: 2)
        }
    }

    private func row(_ title: LocalizedStringKey, icon: String, method: AddCardMethod, tint: Color, index: Int) -> some View {
        Button {
            select(method)
        } label: {
            HStack(spacing: 12) {
                CueMethodIcon(symbol: icon, tint: tint, index: index)
                Text(title).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.forward")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .font(.body.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .frame(minHeight: 50)
            .background(tint.opacity(method == .camera ? 0.13 : 0.07), in: RoundedRectangle(cornerRadius: 13))
            .foregroundStyle(.primary)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("addCard.method.\(method.rawValue)")
    }
}

private struct CueMethodIcon: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    let symbol: String
    let tint: Color
    let index: Int

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .semibold))
            .frame(width: 36, height: 36)
            .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 9))
            .scaleEffect(appeared || reduceMotion ? 1 : 0.83)
            .opacity(appeared || reduceMotion ? 1 : 0.72)
            .accessibilityHidden(true)
            .task {
                guard !appeared else { return }
                if !reduceMotion {
                    try? await Task.sleep(for: .milliseconds(55 + index * 34))
                    guard !Task.isCancelled else { return }
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.73)) { appeared = true }
                } else {
                    appeared = true
                }
            }
    }
}
