import SwiftUI

// The first question of Add: what is it? The kinds in groups, one touch on a whole row. A card comes first, because it is the most usual.
struct KindView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    let form: CardForm
    // The drawings have the colors of their kind, and the same ones every time.
    private static let drawn = Dictionary(uniqueKeysWithValues:Kind.allCases.map { ($0,Item(id:UUID(uuid:(0,0,0,0,0,0,0x40,0,0x80,0,0,0,0,0,3,0)),kind:$0)) })
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:0) {
                Text("What do you want to add?").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader).fixedSize(horizontal:false,vertical:true).padding(.top,24).padding(.bottom,4)
                if let problem = form.problem { ProblemLabel(problem) }
                ForEach(Kind.addGroups,id:\.title) { group in
                    Text(group.title).sectionTitle()
                    VStack(spacing:0) {
                        ForEach(group.kinds,id:\.self) { kind in
                            if kind != group.kinds.first { Hairline().padding(.leading,size.isAccessibilitySize ? 16 : 108) }
                            Button { form.pick(kind) } label: {
                                HStack(spacing:16) {
                                    if !size.isAccessibilitySize, let item = Self.drawn[kind] { Likeness(item).lying(0.5).frame(width:76,height:54) }
                                    Text(kind.choice).font(.title3.weight(.semibold)).foregroundStyle(Theme.ink).multilineTextAlignment(.leading).frame(maxWidth:.infinity,alignment:.leading)
                                    Image(systemName:"chevron.right").font(.body.weight(.semibold)).foregroundStyle(Theme.faint).accessibilityHidden(true)
                                }
                                .padding(.horizontal,16).padding(.vertical,10).frame(minHeight:Metrics.row)
                            }
                            .buttonStyle(RowStyle()).accessibilityLabel(kind.choice)
                        }
                    }
                    .slab()
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal,Metrics.gap).padding(.bottom,Metrics.gap)
            .column()
        }
        .paper()
        .safeAreaInset(edge:.bottom,spacing:0) { BottomBar { BigButton("Cancel",kind:.plain) { model.form = nil } } }
    }
}
