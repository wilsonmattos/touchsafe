import SwiftUI

// A PIN and a Social Security number on a page, see Core/Protected.swift: the same dots whatever they are, the sign of
// Face ID or Touch ID where a copy sign would be, and once shown a ring that empties in ten seconds.

private func faceSymbol(_ name: String) -> String { name == "Touch ID" ? "touchid" : "faceid" }
private func spoken(_ digits: String) -> String { digits.filter { !$0.isWhitespace && $0 != "-" }.map(String.init).joined(separator:" ") }

// The seconds that are left, as a ring that empties.
struct RevealRing: View {
    @ScaledMetric(relativeTo:.callout) private var unit: CGFloat = 1
    var base: CGFloat = 36
    let left: Int
    private var side: CGFloat { base*min(max(1,unit),1.45) }      // larger would crowd the value beside it
    var body: some View {
        ZStack {
            Circle().stroke(Theme.hairline,lineWidth:side/12)
            Circle().trim(from:0,to:CGFloat(left)/CGFloat(AppModel.revealSeconds))
                .stroke(Theme.accent,style:StrokeStyle(lineWidth:side/12,lineCap:.round)).rotationEffect(.degrees(-90))
            Text("\(left)").font(.system(size:side*0.44,weight:.semibold)).monospacedDigit().foregroundStyle(Theme.accent)
        }
        .frame(width:side,height:side)
        .animation(.linear(duration:1),value:left)
        .accessibilityHidden(true)
    }
}

// A picture that shows a protected number: blurred, with a lock, until Face ID or Touch ID.
private struct Veil: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        content
            .blur(radius:on ? 16 : 0,opaque:true)
            .overlay {
                if on {
                    Image(systemName:"lock.fill").font(.title3.weight(.semibold)).foregroundStyle(.white)
                        .frame(width:44,height:44).background(Theme.night.opacity(0.6),in:Circle()).accessibilityHidden(true)
                }
            }
            .clipped()
    }
}
// On a page, while the number of the item is not shown.
private struct PageVeil: ViewModifier {
    @Environment(AppModel.self) private var model
    let item: Item
    func body(content: Content) -> some View { content.modifier(Veil(on:!model.unveils(item))) }
}
extension View {
    func veiled(_ item: Item) -> some View { modifier(PageVeil(item:item)) }
    func veiled(_ on: Bool) -> some View { modifier(Veil(on:on)) }         // in a form, see CardForm.unveils
}

// The PIN among the values. A touch asks Face ID or Touch ID and shows it for ten seconds. Shown, a touch covers it.
struct ProtectedCell: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    let item: Item, line: Line
    private var left: Int? { model.isRevealed(line.field,of:item.id) ? model.revealed?.left : nil }
    var body: some View {
        Button { Task { await model.reveal(line.field,of:item) } } label: {
            Group {
                if size.isAccessibilitySize {
                    VStack(alignment:.leading,spacing:3) { HStack(alignment:.center,spacing:8) { title.frame(maxWidth:.infinity,alignment:.leading); mark }; value }
                } else {
                    HStack(spacing:8) { VStack(alignment:.leading,spacing:3) { title; value }.frame(maxWidth:.infinity,alignment:.leading); mark }
                }
            }
            .padding(.horizontal,16).padding(.vertical,12)
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading).frame(minHeight:70)
            .background { if left != nil { Rectangle().fill(Theme.quiet) } }
        }
        .buttonStyle(RowStyle())
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(left != nil ? line.title : "\(line.title), covered")
        .accessibilityValue(left != nil ? spoken(line.value) : "")
        .accessibilityHint(left != nil ? "Covers it" : "Shows it for ten seconds after \(model.unlockName). It is never copied.")
        .accessibilityAddTraits(.isButton)
    }
    private var title: some View { Text(line.title).font(.subheadline).foregroundStyle(Theme.soft).fixedSize(horizontal:false,vertical:true) }
    @ViewBuilder private var value: some View {
        if left != nil { Text(line.value).font(.system(.title3,design:.monospaced).weight(.semibold)).tracking(4).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.6).frame(minHeight:24) }
        else { CoveredNumber(groups:1,count:CoveredShape.value.count,ending:nil,size:20).frame(minHeight:24) }
    }
    @ViewBuilder private var mark: some View {
        if let left { RevealRing(left:left) }
        else { Image(systemName:faceSymbol(model.unlockName)).font(.body.weight(.medium)).foregroundStyle(Theme.accent).frame(minWidth:36,minHeight:36,alignment:.trailing) }
    }
}

// The head of a Social Security card: its number in the place of a card number, protected like a PIN, and three tiles.
// Copy asks Face ID or Touch ID and copies in one step. Share asks too, because the picture shows the number.
struct ProtectedHead: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    let item: Item
    private var number: String { item[.ssn] }
    private var left: Int? { model.isRevealed(.ssn,of:item.id) ? model.revealed?.left : nil }
    var body: some View {
        VStack(spacing:4) {
            if !CardWords.edges(number).isEmpty {
                Button { Task { await model.reveal(.ssn,of:item) } } label: {
                    VStack(spacing:0) {
                        Text("Social Security number").font(.subheadline).foregroundStyle(Theme.soft).padding(.top,10)
                        Group {
                            if left != nil {
                                Text(number.split(whereSeparator:{ $0 == "-" || $0 == " " }).joined(separator:" ")).font(.system(size:40,weight:.medium,design:.monospaced))
                                    .foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.5)
                            } else {
                                HStack(spacing:22*0.62) { ForEach(Array(CoveredShape.ssn.enumerated()),id:\.offset) { CoveredNumber(groups:1,count:$1,ending:nil,size:22) } }
                            }
                        }
                        .frame(maxWidth:.infinity,minHeight:60)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children:.ignore)
                .accessibilityLabel(left != nil ? "Social Security number" : "Social Security number, covered")
                .accessibilityValue(left != nil ? spoken(number) : "")
                .accessibilityHint(left != nil ? "Covers it" : "Shows it for ten seconds after \(model.unlockName)")
                .accessibilityAddTraits(.isButton)
            }
            tiles.padding(.top,4)
        }
    }
    private var tiles: some View {
        let big = size.isAccessibilitySize, layout = big ? AnyLayout(VStackLayout(spacing:10)) : AnyLayout(HStackLayout(spacing:10))
        let has = !CardWords.edges(number).isEmpty
        return layout {
            if has {
                Button { Task { await model.reveal(.ssn,of:item) } } label: {
                    if let left { label("Cover") { RevealRing(base:26,left:left) } } else { label("Show") { symbol(faceSymbol(model.unlockName)) } }
                }
                .buttonStyle(HeadTile(main:left == nil))
                .accessibilityLabel(left != nil ? "Cover" : "Show Social Security number")
                .accessibilityHint(left != nil ? "Covers the number" : "Shows the number for ten seconds after \(model.unlockName)")
                Button { Task { await model.copyProtected(.ssn,of:item) } } label: { label("Copy") { symbol(left != nil ? "doc.on.doc" : faceSymbol(model.unlockName)) } }
                    .buttonStyle(HeadTile(main:left != nil))
                    .accessibilityLabel("Copy Social Security number")
                    .accessibilityHint(left != nil ? "Copies it to this \(Device.name) only" : "Copies it to this \(Device.name) only, after \(model.unlockName)")
            }
            if !item.photos.isEmpty {
                Button { Task { await model.share(item) } } label: { label("Share") { symbol("square.and.arrow.up") } }
                    .buttonStyle(HeadTile()).accessibilityLabel("Share Picture")
                    .background { if model.viewing == nil { ShareAnchor(packet:packet) { model.sharing = nil } } }
            }
        }
    }
    private var packet: Packet? { if case .sheet(let packet) = model.sharing { return packet } else { return nil } }
    private func symbol(_ name: String) -> some View { Image(systemName:name).font(size.isAccessibilitySize ? .callout.weight(.semibold) : .system(size:22,weight:.semibold)) }
    private func label<Symbol: View>(_ title: String,@ViewBuilder _ symbol: () -> Symbol) -> some View {
        let big = size.isAccessibilitySize, layout = big ? AnyLayout(HStackLayout(spacing:12)) : AnyLayout(VStackLayout(spacing:5))
        return layout {
            symbol().frame(height:26)
            Text(title).font(.callout.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
        }
    }
}
