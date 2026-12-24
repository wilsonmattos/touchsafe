import SwiftUI

// Everything at a glance, in three groups: each thing with its front picture, or a small drawing of itself.
struct ListView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    @State private var finder = Search()
    @FocusState private var typing: Bool
    private static let groups = Kind.listGroups
    // Items of a kind that only a newer TouchSafe knows come last, in a group of their own.
    static let newerGroup = "Needs an Update"
    // Between the row at the top and what begins under it. Rows fade out within it, so at the top of the list no edge shows.
    private static let underRow: CGFloat = 12
    private func items(_ kinds: [Kind]) -> [Item] {
        finder.find(model.items.filter { kinds.contains($0.kind) && !$0.newer })
    }
    // All rows in one line and not in a group of their own: a lazy stack inside another one loses rows.
    private struct Entry: Identifiable {
        let id: String, title: String, item: Item?, first: Bool, last: Bool
        // The first and the last row of a group have its round corners.
        var shape: UnevenRoundedRectangle {
            let top = first ? Metrics.corner : 0, bottom = last ? Metrics.corner : 0
            return UnevenRoundedRectangle(topLeadingRadius:top,bottomLeadingRadius:bottom,bottomTrailingRadius:bottom,topTrailingRadius:top,style:.continuous)
        }
    }
    private var entries: [Entry] {
        (Self.groups.map { ($0.title,items($0.kinds)) }+[(Self.newerGroup,finder.find(model.items.filter(\.newer)))]).flatMap { title,found -> [Entry] in
            guard !found.isEmpty else { return [] }
            return [Entry(id:title,title:title,item:nil,first:false,last:false)]+found.enumerated().map { Entry(id:$1.id.uuidString,title:"",item:$1,first:$0 == 0,last:$0 == found.count-1) }
        }
    }
    var body: some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:0) {
                if model.isOpen && model.items.isEmpty { empty } else { search }
                if model.isOpen, !model.items.isEmpty, !model.items.contains(where:{ finder.finds($0) }) { Text("Nothing found").font(.title3).foregroundStyle(Theme.soft).padding(.leading,16).padding(.top,24) }
                ForEach(entries) { entry in
                    if let item = entry.item {
                        VStack(spacing:0) {
                            if item.newer { NewerRow(item:item) } else {
                                Button { model.path = [item.id] } label: { Row(item:item) }
                                    .buttonStyle(RowStyle(chosen:model.path.last == item.id))
                                    .accessibilityLabel(Self.spoken(item))
                            }
                            if !entry.last { Hairline().padding(.leading,size.isAccessibilitySize ? 16 : Row.indent) }
                        }
                        .background(Theme.raised)
                        .clipShape(entry.shape)
                    } else { Text(entry.title).sectionTitle() }
                }
                if finder.isEmpty { CloudNote(); TrashRow() }
            }
            .padding(.horizontal,Metrics.gap).padding(.top,Self.underRow).padding(.bottom,Metrics.gap)
        }
        .scrollDismissesKeyboard(.immediately)
        .paper()
        .safeAreaInset(edge:.bottom,spacing:0) { PutBackOffer() }
        .safeAreaInset(edge:.top,spacing:0) { top }
    }
    // The name is in the row of the two buttons, so the list begins higher up. The ground under them is solid:
    // no row is read through the name.
    private var top: some View {
        TitleRow {
            let solid = model.items.contains { $0.front != nil }
            TopButton("Settings",symbol:"gearshape",solid:solid) { model.settings = true }
            // No larger than the title bars of iOS grow. To VoiceOver it is as high as the buttons: by the height of its
            // letters alone it would be read after both of them.
            Text("TouchSafe").font(.title2.bold()).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.7)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge).frame(minHeight:Metrics.target).contentShape(.accessibility,Rectangle())
                .accessibilityAddTraits(.isHeader)
            TopButton("Add",symbol:"plus",solid:solid) { model.add(nil) }
        }
        .padding(.horizontal,Metrics.gap).padding(.vertical,4)
        .background { Theme.paper.ignoresSafeArea() }
        .fade(Theme.paper,below:true,height:Self.underRow)
    }
    // The field, and under it the words that were finished with a comma or Return. One touch on the cross empties both.
    private var search: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack(spacing:10) {
                // iOS shrinks an example that does not fit, so the largest letters get a short one.
                Image(systemName:"magnifyingglass").font(.title3.weight(.medium)).dynamicTypeSize(...DynamicTypeSize.accessibility3).foregroundStyle(Theme.ink).accessibilityHidden(true)
                TextField("",text:$finder.text,prompt:Text(size.isAccessibilitySize ? "Search" : "Search your items").foregroundStyle(Theme.soft))
                    .font(.body).foregroundStyle(Theme.ink).autocorrectionDisabled().textInputAutocapitalization(.never)
                    .focused($typing)
                    // Return makes a pill of what is typed. With nothing typed it closes the keyboard.
                    .onSubmit { typing = finder.endText() }
                    .frame(minHeight:Metrics.target)
                    .accessibilityLabel("Search")
                if !finder.isEmpty {
                    Button { finder.clear(); typing = true } label: {
                        Image(systemName:"xmark.circle.fill").font(.title3).dynamicTypeSize(...DynamicTypeSize.accessibility3).foregroundStyle(Theme.soft)
                            .frame(width:Metrics.target,height:Metrics.target).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Clear search")
                }
            }
            .padding(.leading,16).padding(.trailing,finder.isEmpty ? 16 : 4)
            .background(Theme.field,in:Capsule())
            if !finder.pills.isEmpty { SearchPills(pills:finder.pills) { finder.removePill(at:$0) }.padding(.horizontal,4) }
        }
    }
    private var empty: some View {
        VStack(alignment:.leading,spacing:10) {
            Text("Nothing here yet").font(.title2.bold()).foregroundStyle(Theme.ink)
            Text("Add your first item. You can take a picture of it, type in its details, or both.").font(.title3).foregroundStyle(Theme.soft)
            BigButton("Add",symbol:"plus") { model.add(nil) }.padding(.top,8)
        }
        .padding(20).slab()
    }
    static func spoken(_ item: Item) -> String {
        if item.newer { return "\(item.shownTitle), \(Item.newerWords)" }
        var words = [item.shownTitle]
        if let ending = item.ending { words.append("ends in \(CardWords.spoken(ending))") }
        if !item[.expires].isEmpty { words.append("\(item.hasExpired ? "expired" : "expires") \(item[.expires])") }
        let (pictures,files) = (item.pictures.count,item.files.count)
        if pictures > 0 { words.append(pictures == 1 ? "1 picture" : "\(pictures) pictures") }
        if files > 0 { words.append(files == 1 ? "1 file" : "\(files) files") }
        if item.question != nil { words.append("changed on two devices, choose what to keep") }
        return words.joined(separator:", ")
    }
}

// The first and the last at the edges, and between them the second exactly in the middle of the row, however
// wide the other two are. It gets only the room that is left between them, so it never touches one.
private struct TitleRow: Layout {
    func sizeThatFits(proposal: ProposedViewSize,subviews: Subviews,cache: inout ()) -> CGSize {
        CGSize(width:proposal.replacingUnspecifiedDimensions().width,height:subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0)
    }
    func placeSubviews(in bounds: CGRect,proposal: ProposedViewSize,subviews: Subviews,cache: inout ()) {
        let side = max(subviews[0].sizeThatFits(.unspecified).width,subviews[2].sizeThatFits(.unspecified).width)
        subviews[0].place(at:CGPoint(x:bounds.minX,y:bounds.midY),anchor:.leading,proposal:.unspecified)
        subviews[1].place(at:CGPoint(x:bounds.midX,y:bounds.midY),anchor:.center,proposal:ProposedViewSize(width:max(0,bounds.width-2*(side+8)),height:bounds.height))
        subviews[2].place(at:CGPoint(x:bounds.maxX,y:bounds.midY),anchor:.trailing,proposal:.unspecified)
    }
}

struct RowStyle: ButtonStyle {
    var chosen = false
    @Environment(\.horizontalSizeClass) private var width
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .background {
                if configuration.isPressed || chosen && width == .regular { RoundedRectangle(cornerRadius:Metrics.corner-5,style:.continuous).fill(Theme.quiet).padding(5) }
            }
    }
}

// A round button at the top, as large as a finger needs it.
struct TopButton: View {
    @Environment(\.dynamicTypeSize) private var size
    // Over a picture it is white on dark, whatever the picture is.
    // Solid where pictures scroll below it: nobody should read a sign through the red of a card.
    let title: String, symbol: String?, words: String?, overPicture: Bool, solid: Bool, action: () -> Void
    init(_ title: String,symbol: String? = nil,words: String? = nil,overPicture: Bool = false,solid: Bool = false,action: @escaping () -> Void) {
        self.title = title; self.symbol = symbol; self.words = words; self.overPicture = overPicture; self.solid = solid; self.action = action
    }
    var body: some View {
        Button(action:action) {
            HStack(spacing:6) {
                if let symbol = symbol { Image(systemName:symbol).font(.system(size:21,weight:.semibold)) }
                if let words = words { Text(words).font(.body.weight(.semibold)).lineLimit(1) }
            }
            .foregroundStyle(overPicture ? .white : Theme.accent)
            .padding(.horizontal,words == nil ? 6 : 16)
            .frame(minWidth:60,minHeight:Metrics.target)
            .background { if overPicture { Capsule().fill(Theme.night) } }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .floating(solid:(solid || size.isAccessibilitySize) && !overPicture)
        .accessibilityLabel(title)
    }
}

struct Late: View {
    @Environment(\.dynamicTypeSize) private var size
    let date: String
    var body: some View {
        let big = size.isAccessibilitySize
        VStack(alignment:.leading,spacing:0) {
            Label(big ? "Expired" : "Expired \(date)",systemImage:"exclamationmark.circle.fill").labelStyle(.titleAndIcon).lineLimit(1).minimumScaleFactor(big ? 0.5 : 1)
            if big { Text(date).wholeDate() }
        }
        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.late)
        .padding(.leading,big ? 12 : 6).padding(.trailing,big ? 12 : 10).padding(.vertical,big ? 6 : 3)
        .background(Theme.lateBack,in:big ? AnyShape(RoundedRectangle(cornerRadius:Metrics.corner-5,style:.continuous)) : AnyShape(Capsule()))
    }
}

extension Text {
    // A date has no place where it may break. In the largest letters it rather gets a little smaller.
    func wholeDate() -> some View { monospacedDigit().lineLimit(1).minimumScaleFactor(0.5) }
    func sectionTitle() -> some View {
        font(.headline).foregroundStyle(Theme.soft).accessibilityAddTraits(.isHeader).padding(.leading,16).padding(.top,20).padding(.bottom,8)
    }
}

private struct Row: View {
    static let indent: CGFloat = 108
    @Environment(\.dynamicTypeSize) private var size
    let item: Item
    var body: some View {
        let big = size.isAccessibilitySize
        HStack(spacing:16) {
            if !big { picture.frame(width:76,height:54) }
            VStack(alignment:.leading,spacing:4) {
                if big, item.front != nil, !item.guardsPictures { picture.frame(width:96,height:62,alignment:.leading).padding(.bottom,4) }
                Text(item.shownTitle).font(.title3.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(big ? nil : 2).multilineTextAlignment(.leading)
                details
                if item.question != nil { QuestionSign() }
            }
            .frame(maxWidth:.infinity,alignment:.leading)
            Image(systemName:"chevron.right").font(.body.weight(.semibold)).foregroundStyle(Theme.faint).accessibilityHidden(true)
        }
        .padding(.horizontal,16).padding(.vertical,10)
        .frame(minHeight:Metrics.row)
    }
    // The picture of a Social Security card shows its number, so its row has the drawing.
    private var picture: some View { Picture(item.guardsPictures ? nil : item.front,Previews.row) { Likeness(item).lying(0.5) } }
    @ViewBuilder private var details: some View {
        if item.hasExpired { Late(date:item[.expires]) }
        else if let ending = item.ending { CoveredNumber(groups:1,ending:ending,size:17) }
        else if item.kind == .note, !item.title.isEmpty { Text("Notes & files").font(.body).foregroundStyle(Theme.soft) }
        else if !item[.expires].isEmpty && size.isAccessibilitySize {
            VStack(alignment:.leading,spacing:0) { Text("Expires"); Text(item[.expires]).wholeDate() }.font(.body).foregroundStyle(Theme.soft)
        }
        else if !item[.expires].isEmpty { Text("Expires \(item[.expires])").font(.body).monospacedDigit().foregroundStyle(Theme.soft) }
    }
}

// Small dots for what is covered, and the end of the number when it may be seen. It grows with the
// text, as far as the widest one still fits on a phone.
struct CoveredNumber: View {
    @ScaledMetric(relativeTo:.body) private var unit: CGFloat = 1
    var groups = 3, count = 4
    let ending: String?, size: CGFloat
    var body: some View {
        let size = size*min(max(1,unit),2.4)
        HStack(spacing:size*0.62) {
            ForEach(0..<groups,id:\.self) { _ in
                HStack(spacing:size*0.24) { ForEach(0..<count,id:\.self) { _ in Circle().fill(Theme.soft).frame(width:size*0.30) } }
            }
            if let ending = ending { Text(ending).font(.system(size:size*1.06,weight:.medium,design:.monospaced)).foregroundStyle(Theme.ink).fixedSize() }
        }
        .accessibilityHidden(true)
    }
}

// An item of a kind that only a newer TouchSafe knows: its title and what to do about it. It is no button and opens
// nothing, so nothing about it can be changed here. On the Mac it is smaller, as the rows there are.
struct NewerRow: View {
    @Environment(\.dynamicTypeSize) private var size
    let item: Item
    var small = false
    var body: some View {
        HStack(spacing:small ? 14 : 16) {
            if !size.isAccessibilitySize {
                Image(systemName:"arrow.down.app").font(small ? .title2 : .title).foregroundStyle(Theme.soft)
                    .frame(width:small ? 62 : 76,height:small ? 44 : 54)
            }
            VStack(alignment:.leading,spacing:small ? 3 : 4) {
                Text(item.shownTitle).font(small ? .body.weight(.semibold) : .title3.weight(.semibold)).foregroundStyle(Theme.ink)
                Text(Item.newerWords).font(small ? .subheadline : .body).foregroundStyle(Theme.soft)
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
            .frame(maxWidth:.infinity,alignment:.leading)
        }
        .padding(.horizontal,small ? 12 : 16).padding(.vertical,small ? 8 : 10)
        .frame(minHeight:Metrics.row)
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(ListView.spoken(item))
    }
}

// In the place of its page, when such an item was open as a newer version changed its kind.
struct NewerPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var width
    let item: Item
    var body: some View {
        VStack(spacing:12) {
            Image(systemName:"arrow.down.app").font(.system(size:44)).foregroundStyle(Theme.soft).accessibilityHidden(true)
            Text(item.shownTitle).font(.title.bold()).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            Text(Item.newerWords).font(.title3).foregroundStyle(Theme.soft)
        }
        .multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
        .padding(24)
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .background(SwipeBack())
        .paper()
        .safeAreaInset(edge:.top,spacing:0) {
            HStack {
                if width != .regular { TopButton("All Items",symbol:"chevron.left") { model.path = [] } }
                Spacer()
            }
            .padding(.horizontal,Metrics.gap).padding(.vertical,4).frame(minHeight:Metrics.target+8)
        }
    }
}
