import SwiftUI

// MARK: - Add Card Flow Environment

private struct CueCardSavedKey: EnvironmentKey {
    static let defaultValue: (@MainActor (CardModel) -> Void)? = nil
}

private struct IsInAddCardFlowKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var onCueCardSaved: (@MainActor (CardModel) -> Void)? {
        get { self[CueCardSavedKey.self] }
        set { self[CueCardSavedKey.self] = newValue }
    }

    var isInAddCardFlow: Bool {
        get { self[IsInAddCardFlowKey.self] }
        set { self[IsInAddCardFlowKey.self] = newValue }
    }
}

// MARK: - Shared Header Metrics

enum AddCardFlowMetrics {
    static let navigationRowHeight: CGFloat = 44
    static let segmentRowHeight: CGFloat = 36
    static let modeSelectorRowHeight: CGFloat = 52
    static let rowSpacing: CGFloat = 8

    static let lastTabUserDefaultsKey = "lastAddCardTabIndex"

    static func headerHeight(hasModeSelector: Bool) -> CGFloat {
        var height = navigationRowHeight + rowSpacing + segmentRowHeight
        if hasModeSelector {
            height += rowSpacing + modeSelectorRowHeight
        }
        return height
    }
}

struct CardCueSaveError: LocalizedError {
    var errorDescription: String? { String(localized: "Card wasn’t saved. Your edits are still here. Try again.") }
}
