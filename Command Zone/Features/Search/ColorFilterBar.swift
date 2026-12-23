import SwiftUI

/// A row of mana symbols that toggle which colors are included. Deselected colors are dimmed.
struct ColorFilterBar: View {
    @Binding var selection: Set<ManaColor>

    var body: some View {
        HStack(spacing: 4) {
            ForEach(ManaColor.allCases, id: \.self) { color in
                let isSelected = selection.contains(color)

                Button {
                    selection.formSymmetricDifference([color])
                } label: {
                    Image(color.symbol)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 28, height: 28)
                        .opacity(isSelected ? 1 : 0.25)
                        .frame(width: 40, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(color.name)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 4)
        .animation(.easeOut(duration: 0.15), value: selection)
    }
}

private extension ManaColor {
    var symbol: ImageResource {
        switch self {
        case .white: .manaWhite
        case .blue: .manaBlue
        case .black: .manaBlack
        case .red: .manaRed
        case .green: .manaGreen
        }
    }

    var name: LocalizedStringKey {
        switch self {
        case .white: "White"
        case .blue: "Blue"
        case .black: "Black"
        case .red: "Red"
        case .green: "Green"
        }
    }
}

#Preview {
    @Previewable @State var selection = Set(ManaColor.allCases)
    ColorFilterBar(selection: $selection)
}
