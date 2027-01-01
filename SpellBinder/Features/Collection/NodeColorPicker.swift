import SwiftUI

/// A grid of every color a node can have. The selected one has a ring around it.
struct NodeColorPicker: View {
    @Binding var selection: NodeColor

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 4)], spacing: 4) {
            ForEach(NodeColor.allCases, id: \.self) { color in
                let isSelected = color == selection

                Button {
                    selection = color
                } label: {
                    Circle()
                        .fill(color.color)
                        .frame(width: 32, height: 32)
                        .padding(4)
                        .overlay {
                            Circle()
                                .strokeBorder(.secondary, lineWidth: 2.5)
                                .opacity(isSelected ? 1 : 0)
                        }
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(color.name))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .animation(.easeOut(duration: 0.15), value: selection)
        .sensoryFeedback(.selection, trigger: selection)
    }
}

#Preview {
    @Previewable @State var selection = NodeColor.blue
    Form {
        NodeColorPicker(selection: $selection)
    }
}
