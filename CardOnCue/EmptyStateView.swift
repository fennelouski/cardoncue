import SwiftUI

/// Bounded, decorative motion. It never gates a control or repeats.
struct CardCueArt: View {
    enum Kind: Hashable { case welcome, library, search, archive, locations, saved }
    let kind: Kind
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var settled = false

    static let cobalt = Color(red: 7/255, green: 87/255, blue: 167/255)
    static let pale = Color(red: 228/255, green: 240/255, blue: 254/255)
    static let mint = Color(red: 214/255, green: 237/255, blue: 225/255)
    private var blue: Color { scheme == .dark ? Color(red: 0.38, green: 0.69, blue: 0.98) : Self.cobalt }
    private var pale: Color { scheme == .dark ? blue.opacity(0.24) : Self.pale }
    private var mint: Color { scheme == .dark ? Color.green.opacity(0.22) : Self.mint }
    private var atRest: Bool { reduceMotion || settled }

    var body: some View {
        ZStack {
            switch kind {
            case .welcome:
                tile(mint, width: 150, height: 86)
                    .offset(x: atRest ? -17 : -4, y: atRest ? 3 : 8)
                    .rotationEffect(.degrees(atRest ? -9 : 0))
                tile(pale, width: 150, height: 86)
                    .offset(x: atRest ? 18 : 5, y: atRest ? 16 : 8)
                    .rotationEffect(.degrees(atRest ? 7 : 0))
                tile(Self.cobalt, width: 150, height: 86)
                    .overlay {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("MARKET CLUB").font(.system(size: 10, weight: .bold))
                            Image(systemName: "barcode").resizable().scaledToFit().frame(width: 103, height: 25)
                        }
                        .foregroundStyle(.white)
                    }
                    .offset(y: atRest ? -16 : 4)
            case .library:
                tile(mint).offset(x: 9, y: 8)
                tile(pale)
                    .overlay { symbol("plus") }
                    .offset(x: atRest ? -8 : 0, y: atRest ? -6 : 2)
                    .modifier(CueBreathe(lift: 3.5, expansion: 0.032))
            case .search:
                tile(pale).overlay { symbol("barcode").offset(x: 5) }
                symbol("magnifyingglass")
                    .font(.system(size: 29, weight: .semibold))
                    .background(Circle().fill(mint).padding(-8))
                    .offset(x: atRest ? -25 : -13, y: 9)
            case .archive:
                tile(pale, width: 72, height: 46)
                    .offset(y: atRest ? -14 : -27)
                tile(mint, width: 102, height: 38)
                    .overlay { Capsule().fill(blue).frame(width: 29, height: 4) }
                    .offset(y: 12)
            case .locations:
                tile(pale).overlay { symbol("map") }
                symbol("mappin.circle.fill")
                    .background(Circle().fill(scheme == .dark ? Color.black : .white))
                    .offset(x: 32, y: atRest ? -13 : -24)
            case .saved:
                tile(mint, width: 92, height: 42)
                    .overlay { Capsule().fill(blue.opacity(0.6)).frame(width: 56, height: 3) }
                    .offset(y: 12)
                tile(pale, width: 68, height: 40)
                    .overlay { symbol("checkmark") }
                    .offset(y: atRest ? -8 : -30)
            }
        }
        .frame(width: kind == .welcome ? 222 : 138, height: kind == .welcome ? 145 : 85)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task {
            // Let the first frame display the stacked cards before fanning them out.
            if !reduceMotion {
                try? await Task.sleep(for: .milliseconds(65))
            }
            guard !Task.isCancelled else { return }
            settle()
        }
        .onChange(of: reduceMotion) { _, _ in settled = true }
    }

    private func settle() {
        guard !settled else { return }
        if reduceMotion {
            settled = true
        } else {
            withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: kind == .welcome ? 0.48 : 0.24)) {
                settled = true
            }
        }
    }

    private func tile(_ color: Color, width: CGFloat = 92, height: CGFloat = 55) -> some View {
        RoundedRectangle(cornerRadius: 13).fill(color).frame(width: width, height: height)
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 24, weight: .medium)).foregroundStyle(blue)
    }
}

struct CardCueEmptyState: View {
    let kind: CardCueArt.Kind
    let title: LocalizedStringKey
    var message: LocalizedStringKey? = nil
    var button: LocalizedStringKey? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 10) {
                    CardCueArt(kind: kind).id(kind).padding(.bottom, 3)
                    Text(title)
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    if let message {
                        Text(message)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if let button, let action {
                        Button(action: action) {
                            Text(button).font(.subheadline.weight(.semibold))
                                .frame(minHeight: 44).padding(.horizontal, 10)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(CardCueArt.cobalt)
                        .padding(.top, 8)
                    }
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 24)
                .padding(.vertical, 24)
                .frame(maxWidth: 450)
                .frame(minHeight: geometry.size.height)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

/// One recurring card shape anchors the journey. The shell survives a stage
/// change; only the little stamp and the backing layers change.
struct CueJourneyCard: View {
    enum Stage: Hashable {
        case welcome, methodPicker, scan, photo, manual, review, saved

        var symbol: String {
            switch self {
            case .welcome: return "barcode"
            case .methodPicker: return "plus"
            case .scan: return "viewfinder"
            case .photo: return "photo.on.rectangle"
            case .manual: return "keyboard"
            case .review: return "checkmark.seal"
            case .saved: return "checkmark"
            }
        }

        var label: String {
            switch self {
            case .welcome: return "MARKET CLUB"
            case .methodPicker: return "CARDONCUE"
            default: return ""
            }
        }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var drawn = false
    @State private var stamped = false
    let stage: Stage
    let width: CGFloat

    private var open: Bool { drawn || reduceMotion }
    private var tall: Bool { width >= 88 }
    private var backSpread: CGFloat { stage == .welcome ? 1 : stage == .methodPicker ? 0.58 : 0.26 }
    private var count: CGFloat { open ? backSpread : 0 }
    private var glyphReady: Bool { stamped || reduceMotion }

    var body: some View {
        ZStack {
            if tall {
                RoundedRectangle(cornerRadius: width * 0.18)
                    .fill(CardCueArt.cobalt.opacity(scheme == .dark ? 0.14 : 0.08))
                    .frame(width: width * 1.24, height: width * 0.78)
                    .rotationEffect(.degrees(open ? -3 : -15))
            }

            shell(CardCueArt.mint.opacity(scheme == .dark ? 0.62 : 1))
                .rotationEffect(.degrees(-16 * count))
                .offset(x: -width * 0.15 * count, y: width * 0.10 * count)
            shell(CardCueArt.pale.opacity(scheme == .dark ? 0.82 : 1))
                .rotationEffect(.degrees(15 * count))
                .offset(x: width * 0.16 * count, y: width * 0.14 * count)

            shell(CardCueArt.cobalt)
                .overlay {
                    HStack(spacing: width * 0.07) {
                        if tall, !stage.label.isEmpty {
                            Text(verbatim: stage.label)
                                .font(.system(size: width * 0.062, weight: .bold))
                                .tracking(0.6)
                        }
                        ZStack {
                            Image(systemName: stage.symbol)
                                .font(.system(size: width * (tall ? 0.23 : 0.31), weight: .semibold))
                                .id(stage)
                                .scaleEffect(glyphReady ? 1 : 0.72)
                                .opacity(glyphReady ? 1 : 0.56)
                                .transition(reduceMotion ? .opacity :
                                    .scale(scale: 0.55).combined(with: .opacity))
                        }
                        .frame(width: width * 0.29, height: width * 0.34)
                    }
                    .foregroundStyle(.white)
                }
                .shadow(color: CardCueArt.cobalt.opacity(tall ? 0.28 : 0), radius: width * 0.08, x: 0, y: width * 0.04)
                .rotationEffect(.degrees(open ? 0 : -8))
                .offset(y: open ? -width * 0.09 * backSpread : width * 0.09)
                .modifier(CueBreathe(lift: tall ? 3.5 : 1.45, expansion: tall ? 0.018 : 0.035))
        }
        .frame(width: width * (tall ? 1.35 : 1.10), height: width * 0.83)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .animation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.42, dampingFraction: 0.81), value: stage)
        .task {
            guard !drawn else { return }
            if !reduceMotion {
                try? await Task.sleep(for: .milliseconds(tall ? 120 : 60))
                guard !Task.isCancelled else { return }
                withAnimation(.spring(response: tall ? 0.72 : 0.37, dampingFraction: 0.82)) { drawn = true }
                try? await Task.sleep(for: .milliseconds(tall ? 200 : 90))
                guard !Task.isCancelled else { return }
                withAnimation(.spring(response: 0.33, dampingFraction: 0.76)) { stamped = true }
            } else {
                drawn = true
                stamped = true
            }
        }
    }

    private func shell(_ tint: Color) -> some View {
        RoundedRectangle(cornerRadius: width * 0.12)
            .fill(tint)
            .frame(width: width, height: width * 0.61)
    }
}

extension View {
    @ViewBuilder
    func cardCloudPreviewBanner() -> some View {
        #if DEBUG
        if CardCloudSync.isPreviewEnabled {
            safeAreaInset(edge: .top, spacing: 0) {
                Text(verbatim: KeychainService.sealedPreview
                    ? "iCloud preview V2 · Synthetic cards only"
                    : "iCloud preview V1 · Synthetic cards only")
                    .font(.caption.bold())
                    .padding(6)
                    .frame(maxWidth: .infinity)
                    .background(.yellow.opacity(0.3))
            }
        } else { self }
        #else
        self
        #endif
    }
}

extension CardCloudSync.Activity {
    var needsAttention: Bool {
        switch self {
        case .waiting, .waitingForKey, .accountChanged, .conflicts: return true
        case .idle, .queued, .synced: return false
        }
    }
}

struct CardCueSyncSettings: View {
    let activity: CardCloudSync.Activity
    let available: Bool
    @Binding var enabled: Bool

    var body: some View {
        Form {
            Section {
                Toggle("Sync cards with iCloud", isOn: Binding(
                    get: { available && enabled },
                    set: { if available { enabled = $0 } }
                ))
                    .disabled(!available)
                    .accessibilityIdentifier("icloud.sync.toggle")
                LabeledContent("Status") { status }
            } footer: {
                #if DEBUG
                if available {
                    Text("This preview syncs test cards. Turning sync off keeps them on this device.")
                } else {
                    localStorageNotice
                }
                #else
                localStorageNotice
                #endif
            }
        }
        .navigationTitle("iCloud")
    }

    private var localStorageNotice: Text {
        Text("Cards are saved on this device. iCloud sync isn’t available in this build.")
    }

    private var status: Text {
        #if DEBUG
        if !available { return Text("Not available") }
        if !enabled { return Text("Off") }
        switch activity {
        case .idle: return Text("Checking iCloud")
        case .synced: return Text("Synced")
        case .queued: return Text("Waiting to send changes")
        case .waitingForKey: return Text("Waiting for the card key")
        case .waiting: return Text("Waiting for iCloud")
        case .accountChanged: return Text("Paused because your Apple Account changed")
        case .conflicts(let count): return Text("Conflicts on this device · \(count)")
        }
        #else
        return Text("Not available")
        #endif
    }
}

/// Deliberate idle motion on artwork, not on controls, text, or scannable codes.
private struct CueBreathe: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    let lift: CGFloat
    let expansion: CGFloat

    func body(content: Content) -> some View {
        if reduceMotion || scenePhase != .active {
            content
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                let phase = CGFloat((1 - cos(timeline.date.timeIntervalSinceReferenceDate * 2 * .pi / 3.6)) / 2)
                content
                    .scaleEffect(1 + phase * expansion)
                    .offset(y: -phase * lift)
            }
        }
    }
}

struct CueLivingAddGlyph: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6)
                .fill(CardCueArt.cobalt.opacity(0.19))
                .frame(width: 25, height: 16)
                .rotationEffect(.degrees(-12))
                .offset(x: -2, y: 2)
            RoundedRectangle(cornerRadius: 6)
                .fill(CardCueArt.cobalt)
                .frame(width: 25, height: 16)
                .overlay {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                }
                .modifier(CueBreathe(lift: 2.5, expansion: 0.052))
                .offset(x: 2, y: -1)
        }
        .frame(width: 34, height: 32)
        .accessibilityHidden(true)
    }
}
