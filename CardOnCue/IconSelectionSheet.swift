import SwiftUI

struct IconSelectionSheet: View {
    let card: CardModel
    @Binding var selectedIcon: CardIcon?

    var body: some View {
        IconSelectionView(selectedIcon: $selectedIcon, card: card)
    }
}
