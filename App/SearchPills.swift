import SwiftUI

// The finished words of the search, under its field: one touch on a pill takes it off. A small "or" stands
// before every pill but the first, because a list shows what fits any of them. The "or" stays with its
// pill when the row breaks, and a long pill keeps both of its ends.
struct SearchPills: View {
    let pills: [String]
    let remove: (Int) -> Void
    var body: some View {
        Flow(spacing:8) {
            ForEach(Array(pills.enumerated()),id:\.offset) { i,word in
                HStack(spacing:8) {
                    if i > 0 { Text("or").font(.subheadline).foregroundStyle(Theme.soft).fixedSize().accessibilityHidden(true) }
                    Button { remove(i) } label: {
                        HStack(spacing:8) {
                            Text(word).font(.body).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
                            Image(systemName:"xmark").font(.footnote.weight(.bold)).foregroundStyle(Theme.soft).accessibilityHidden(true)
                        }
                        .padding(.horizontal,14).frame(minHeight:max(36,Metrics.target-8))
                        .background(Theme.quiet,in:Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(word)")
                }
            }
        }
    }
}

// Rows from the left that break when the next one does not fit. Nothing is wider than the row.
private struct Flow: Layout {
    var spacing: CGFloat
    private func place(_ width: CGFloat,_ subviews: Subviews) -> (frames: [CGRect],size: CGSize) {
        var frames: [CGRect] = [], x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        for view in subviews {
            var size = view.sizeThatFits(ProposedViewSize(width:width,height:nil))
            size.width = min(size.width,width)
            if x > 0 && x+size.width > width { x = 0; y += row+spacing; row = 0 }
            frames.append(CGRect(origin:CGPoint(x:x,y:y),size:size))
            x += size.width+spacing; row = max(row,size.height)
        }
        return (frames,CGSize(width:frames.map(\.maxX).max() ?? 0,height:y+row))
    }
    func sizeThatFits(proposal: ProposedViewSize,subviews: Subviews,cache: inout ()) -> CGSize { place(proposal.width ?? .infinity,subviews).size }
    func placeSubviews(in bounds: CGRect,proposal: ProposedViewSize,subviews: Subviews,cache: inout ()) {
        for (view,frame) in zip(subviews,place(bounds.width,subviews).frames) {
            view.place(at:CGPoint(x:bounds.minX+frame.minX,y:bounds.minY+frame.minY),proposal:ProposedViewSize(frame.size))
        }
    }
}
