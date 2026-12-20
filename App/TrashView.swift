import SwiftUI

// Everything about the Trash that can be seen. What it does is in Core/TrashModel.swift.

// At the end of an item's page and of its form: easy to find there, and far from the buttons that are used every day.
// It only asks. The question is large and its strong button keeps the item.
struct DeleteButton: View {
    @Environment(AppModel.self) private var model
    let item: Item
    var unsaved = false
    var body: some View {
        BigButton("Delete \(item.kind.long)",symbol:"trash",kind:.plain) { model.askDelete(item,unsaved:unsaved) }
            .padding(.top,40)
    }
}

// The way to the Trash, below the list. Only when there is something in it.
struct TrashRow: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let trash = model.bin.trash
        if !trash.isEmpty {
            Button { model.openTrash() } label: {
                HStack(spacing:16) {
                    Image(systemName:"trash").font(.title3.weight(.semibold)).foregroundStyle(Theme.accent).accessibilityHidden(true)
                    VStack(alignment:.leading,spacing:2) {
                        Text("Trash").font(.title3.weight(.semibold)).foregroundStyle(Theme.ink)
                        Text(trash.count).font(.body).foregroundStyle(Theme.soft).multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth:.infinity,alignment:.leading)
                    Image(systemName:"chevron.right").font(.body.weight(.semibold)).foregroundStyle(Theme.faint).accessibilityHidden(true)
                }
                .padding(.horizontal,20).padding(.vertical,10).frame(minHeight:Metrics.row)
            }
            .buttonStyle(RowStyle(chosen:model.path.first == AppModel.trashPage))
            .accessibilityLabel("Trash, \(trash.count)")
            .slab()
            .padding(.top,32)
        }
    }
}

private extension Trash.Thing {
    // What stands for it: the picture that was taken out, or the front of the whole thing.
    var picture: PhotoInfo? { isPicture ? item.photos.first.flatMap { $0.isPicture ? $0 : nil } : item.front }
    var file: FileInfo? { isPicture ? item.photos.first?.file : nil }         // a file that was taken out of its item
    var face: Likeness.Face { isPicture && item.photos.first?.side == .back ? .back : .front }
}

struct TrashView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var width
    var body: some View {
        let trash = model.bin.trash
        ScrollView {
            VStack(alignment:.leading,spacing:0) {
                Text("Trash").font(.largeTitle.bold()).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader).padding(.top,4)
                Text(trash.isEmpty ? "The Trash is empty." : "What you delete waits here for 30 days. Then it is gone for good.")
                    .font(.title3).foregroundStyle(Theme.soft).fixedSize(horizontal:false,vertical:true).padding(.top,6)
                group("Items",trash.items)
                group("Pictures & files",trash.pictures)
                if !trash.isEmpty { BigButton("Empty the Trash",kind:.plain) { model.askEmpty() }.padding(.top,40) }
            }
            .padding(.horizontal,Metrics.gap).padding(.bottom,32)
            .column()
        }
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
    @ViewBuilder private func group(_ title: String,_ things: [Trash.Thing]) -> some View {
        if !things.isEmpty {
            Text(title).sectionTitle()
            VStack(spacing:0) {
                ForEach(things) { thing in
                    Button { model.openThrown(thing.id) } label: { ThrownRow(thing:thing) }
                        .buttonStyle(RowStyle())
                        .accessibilityLabel([thing.title,thing.isPicture ? "of \(thing.item.shownTitle)" : "",thing.left].filter { !$0.isEmpty }.joined(separator:", "))
                    if thing.id != things.last?.id { Hairline().padding(.leading,16) }
                }
            }
            .slab()
        }
    }
}

private struct ThrownRow: View {
    @Environment(\.dynamicTypeSize) private var size
    let thing: Trash.Thing
    var body: some View {
        HStack(spacing:16) {
            if !size.isAccessibilitySize { if let file = thing.file { FileSign(symbol:file.kind.symbol,words:file.kind.words,small:true).frame(width:76,height:54) } else { Picture(thing.item.guardsPictures ? nil : thing.picture,Previews.row) { Likeness(thing.item,thing.face).lying(0.5) }.frame(width:76,height:54) } }
            VStack(alignment:.leading,spacing:4) {
                Text(thing.title).font(.title3.weight(.semibold)).foregroundStyle(Theme.ink)
                if thing.isPicture { Text(thing.item.shownTitle).font(.body).foregroundStyle(Theme.soft) }
                Text(thing.left).font(.body).foregroundStyle(Theme.soft)
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
            .frame(maxWidth:.infinity,alignment:.leading)
            Image(systemName:"chevron.right").font(.body.weight(.semibold)).foregroundStyle(Theme.faint).accessibilityHidden(true)
        }
        .padding(.horizontal,16).padding(.vertical,10).frame(minHeight:Metrics.row)
    }
}

// One deleted thing. Its numbers are covered as on every page, and what can be done with it stays at the bottom.
struct ThrownView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.dynamicTypeSize) private var size
    let thing: Trash.Thing
    private var shown: Bool { model.uncovered == thing.id }
    var body: some View {
        let item = thing.item, one = item.photos.count == 1 || size.isAccessibilitySize
        ScrollView {
            VStack(spacing:0) {
                if let file = thing.file { FileSign(symbol:file.kind.symbol,words:"\(file.kind.words), \(file.sizeWords)").frame(width:180,height:116) }
                else { Picture(item.guardsPictures ? nil : thing.picture,Previews.page) { Likeness(item,thing.face).lying(2) }.frame(height:item.kind == .passport || item.kind == .note ? 126 : 116) }
                Text(thing.title).font(.title.bold()).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
                    .fixedSize(horizontal:false,vertical:true).accessibilityAddTraits(.isHeader).padding(.top,16)
                if thing.isPicture { Text(item.shownTitle).font(.title3).foregroundStyle(Theme.soft).multilineTextAlignment(.center).padding(.top,2) }
                Label("In the Trash, \(thing.left)",systemImage:"trash").font(.body.weight(.medium)).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                    .fixedSize(horizontal:false,vertical:true)
                    .padding(.horizontal,16).padding(.vertical,10).background(Theme.quiet,in:RoundedRectangle(cornerRadius:Metrics.corner,style:.continuous)).padding(.top,12)
                if let number = item.lines.first(where:{ $0.field == .number }) {
                    NumberLine(item:item,line:number,shown:shown) { withAnimation(still ? nil : .snappy(duration:0.25)) { model.toggleCover(thing.id) } }.padding(.top,4)
                }
                Details(item:item,shown:shown).padding(.top,Metrics.gap)
                PhotoTiles(item:item,columns:one ? 1 : 2)
                Notes(item:item,lines:item.lines.filter { $0.field == .notes })
            }
            .padding(.horizontal,Metrics.gap).padding(.bottom,32)
            .column()
        }
        .background(SwipeBack())
        .paper()
        .safeAreaInset(edge:.top,spacing:0) {
            HStack { TopButton("Back to the Trash",symbol:"chevron.left") { model.openTrash() }; Spacer() }
                .padding(.horizontal,Metrics.gap).padding(.vertical,4)
        }
        .safeAreaInset(edge:.bottom,spacing:0) {
            BottomBar {
                BigButton("Delete for Good",kind:.plain) { model.askForGood(thing) }
                BigButton("Put Back",symbol:"arrow.uturn.backward",busy:model.bin.busy) { Task { await model.putBack(thing) } }
            }
        }
    }
}

// Below the list after a deletion. It waits until the person goes on, so nobody has to hurry.
struct PutBackOffer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    var body: some View {
        if let offer = model.bin.offer {
            let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment:.leading,spacing:10)) : AnyLayout(HStackLayout(spacing:12))
            layout {
                VStack(alignment:.leading,spacing:2) {
                    Text(offer.title).font(.headline).lineLimit(size.isAccessibilitySize ? 2 : 1)
                    Text("is in the Trash").font(.body)
                }
                .foregroundStyle(Theme.ink).frame(maxWidth:.infinity,alignment:.leading)
                .accessibilityElement(children:.combine)
                BigButton("Put Back",symbol:"arrow.uturn.backward",busy:model.bin.busy) { Task { await model.takeOffer() } }
                    .frame(maxWidth:size.isAccessibilitySize ? .infinity : 180)
            }
            .padding(.horizontal,Metrics.gap).padding(.vertical,12)
            .background { Theme.paper.ignoresSafeArea() }
            .fade(Theme.paper)
            .onAppear { AccessibilityNotification.Announcement("\(offer.title) is in the Trash. Put Back is at the bottom of the screen.").post() }
        }
    }
}

extension View {
    // The questions before something goes. Only the view in front shows them.
    func trashQuestions(when front: Bool) -> some View { modifier(TrashQuestions(front:front)) }
}

private struct TrashQuestions: ViewModifier {
    @Environment(AppModel.self) private var model
    let front: Bool
    func body(content: Content) -> some View {
        content.overlay {
            if front, let question = model.bin.question {
                Panel(title:question.title,text:question.text) {
                    BigButton(question.go,kind:.plain) { Task { await model.answerTrash() } }
                    BigButton(question.stay) { model.bin.question = nil }
                }
            }
        }
    }
}
