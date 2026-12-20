import SwiftUI

// Which side a picture shows.
struct SideChoice: View {
    @Environment(\.dynamicTypeSize) private var size
    @Binding var side: Side
    var body: some View {
        HStack(spacing:8) {
            ForEach(Side.allCases,id:\.self) { each in
                // One size for all three, as large as the longest word allows. Each shrunk by itself, they would differ.
                Button { side = each } label: {
                    Text(each.title).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.5)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility2).padding(.horizontal,size.isAccessibilitySize ? -8 : 0)
                }
                    .buttonStyle(BigStyle(kind:each == side ? .main : .plain))
                    .accessibilityAddTraits(each == side ? .isSelected : [])
            }
        }
    }
}
