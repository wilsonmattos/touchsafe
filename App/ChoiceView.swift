import SwiftUI

// What to keep after two devices changed the same thing apart. The words come from Core/Choosing.swift.

// On the item's page, above everything else. It only leads to the question and stands in no way.
struct QuestionLine: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    let item: Item
    var body: some View {
        if item.question != nil {
            let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment:.leading,spacing:8)) : AnyLayout(HStackLayout(spacing:14))
            Button { model.openChoice(item.id) } label: {
                layout {
                    Image(systemName:Self.symbol).font(.title3.weight(.semibold)).foregroundStyle(Theme.accent)
                    Text(Question.line).font(.body.weight(.medium)).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                        .fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading)
                    Text("Choose").font(.body.weight(.semibold)).foregroundStyle(Theme.accent)
                }
                .padding(.horizontal,16).padding(.vertical,12).frame(maxWidth:.infinity,minHeight:Metrics.button,alignment:.leading)
                .background(Theme.quiet,in:RoundedRectangle(cornerRadius:Metrics.corner,style:.continuous))
                .contentShape(RoundedRectangle(cornerRadius:Metrics.corner,style:.continuous))
            }
            .buttonStyle(.plain)
            .accessibilityElement(children:.ignore).accessibilityLabel(Question.line).accessibilityHint("Shows both").accessibilityAddTraits(.isButton)
            .padding(.top,6).padding(.bottom,20)
        }
    }
    static let symbol = "arrow.triangle.branch"
}

// On its row in the list
struct QuestionSign: View {
    var body: some View {
        Label { Text(Question.sign).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true) } icon: { Image(systemName:QuestionLine.symbol) }
            .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
    }
}

struct ChoiceView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    @State private var room: CGFloat = 400
    let id: UUID
    var body: some View {
        let item = model.item(id), question = item?.question
        ScrollViewReader { pages in
        ScrollView {
            VStack(alignment:.leading,spacing:0) {
                if let item = item, let question = question { page(item,question) }
                else if model.isOpen { Text("Nothing is left to choose here.").font(.title3).foregroundStyle(Theme.soft).padding(.top,24) }
            }
            .frame(maxWidth:.infinity,alignment:.leading)
            .padding(.horizontal,Metrics.gap).padding(.bottom,32)
            .frame(maxWidth:760).frame(maxWidth:.infinity)
        }
        .onGeometryChange(for:CGFloat.self) { $0.size.width } action: { room = $0 }
        .background(SwipeBack())
        .paper()
        .safeAreaInset(edge:.top,spacing:0) {
            HStack {
                TopButton("Back without choosing",symbol:"chevron.left") { model.path = [id] }
                Spacer()
                if let question = question, question.hasSecret, !model.choice.picks.deletes {
                    TopButton(shown ? "Cover the numbers" : "Show the numbers",symbol:shown ? "eye.slash" : "eye",words:shown ? "Cover" : "Show") { model.toggleCover(AppModel.choosePage) }
                }
            }
            .padding(.horizontal,Metrics.gap).padding(.vertical,4)
        }
        .safeAreaInset(edge:.bottom,spacing:0) {
            if let question = question {
                BottomBar {
                    // While something is missing the button says what, and leads there.
                    if question.answer(model.choice.picks) == nil { BigButton("Pick One Text First",symbol:"arrow.up",kind:.plain) { withAnimation { pages.scrollTo("texts",anchor:.top) } } }
                    else { BigButton("Keep My Choice",symbol:"checkmark",busy:model.choice.busy) { Task { await model.finishChoice(question) } } }
                }
            }
        }
        }
    }
    private var shown: Bool { model.uncovered == AppModel.choosePage }

    @ViewBuilder private func page(_ item: Item,_ question: Question) -> some View {
        let picks = model.choice.picks
        Text("Choose What to Keep").font(.largeTitle.bold()).foregroundStyle(Theme.ink).fixedSize(horizontal:false,vertical:true).accessibilityAddTraits(.isHeader).padding(.top,4)
        Text("\(item.shownTitle) was changed on two devices. What you do not keep waits in the Trash for 30 days, and you can put it back.")
            .font(.title3).foregroundStyle(Theme.soft).fixedSize(horizontal:false,vertical:true).padding(.top,6)
        if let words = question.deletion(item.kind) {
            Text("Keep or delete").sectionTitle()
            VStack(alignment:.leading,spacing:0) {
                plain(words).padding(16)
                Hairline().padding(.leading,16)
                PickRow("Keep it",chosen:!picks.deletes) { model.choice.picks.deletes = false }
                Hairline().padding(.leading,56)
                PickRow("Move it to the Trash",chosen:picks.deletes) { model.choice.picks.deletes = true }
            }
            .slab()
        }
        if !picks.deletes {
            if question.texts.count > 1 { texts(question) }
            if !question.photos.isEmpty { pictures(item,question) }
            if let lost = question.lost { ProblemLabel(lost).padding(.top,20) }
        }
        Label { Text(question.outcome(picks)).fixedSize(horizontal:false,vertical:true) } icon: { Image(systemName:"trash") }
            .font(.body.weight(.medium)).foregroundStyle(Theme.ink).frame(maxWidth:.infinity,alignment:.leading).padding(16)
            .background(Theme.quiet,in:RoundedRectangle(cornerRadius:Metrics.corner,style:.continuous))
            .accessibilityElement(children:.combine).accessibilityIdentifier("outcome")
            .padding(.top,24)
    }
    private func plain(_ words: String) -> some View { Text(words).font(.body).foregroundStyle(Theme.ink).fixedSize(horizontal:false,vertical:true) }

    // The texts
    @ViewBuilder private func texts(_ question: Question) -> some View {
        let many = question.texts.count
        // Next to each other where every one of them still has room for a number.
        let together = !size.isAccessibilitySize && (room-32)/CGFloat(many) >= 160
        Text("Pick one text").sectionTitle().id("texts")
        if question.differences.isEmpty { plain("They differ in something that this version of TouchSafe cannot show.").padding(.horizontal,16).padding(.bottom,12) }
        if together { Versions(question:question,columns:Array(0..<many),shown:shown) }
        else { VStack(spacing:12) { ForEach(0..<many,id:\.self) { Versions(question:question,columns:[$0],shown:shown) } } }
        if !question.same.isEmpty {
            Text(many == 2 ? "The same in both" : "The same in all").sectionTitle()
            VStack(alignment:.leading,spacing:12) {
                ForEach(question.same) { row in ValueCell(row:row,item:question.texts[0].item,value:row.values[0],shown:shown) }
            }
            .frame(maxWidth:.infinity,alignment:.leading).padding(16).slab()
        }
    }

    // The pictures
    @ViewBuilder private func pictures(_ item: Item,_ question: Question) -> some View {
        Text(question.photos.contains { !$0.info.isPicture } ? "Pictures & files" : question.photos.count == 1 ? "The picture" : "The pictures").sectionTitle()
        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10,alignment:.top),count:size.isAccessibilitySize ? 1 : 2),spacing:10) {
            ForEach(question.photos,id:\.info.id) { photo in OfferedPicture(item:item,question:question,photo:photo) }
        }
        let offers = question.photoPicks, now = question.photos(model.choice.picks)
        if offers.count > 1 {
            VStack(spacing:0) {
                ForEach(offers) { offer in
                    PickRow(offer.title,chosen:offer.photos == now) { model.choice.picks.photos = offer.photos }
                    if offer.id != offers.last?.id { Hairline().padding(.leading,56) }
                }
            }
            .slab().padding(.top,10)
        } else {
            plain("It was marked as another side on each device. It says \(item.title(of:question.photos[0].info)) now, and Edit can change that.").padding(16)
        }
    }
}

// One of several, as a whole row that takes the touch. The circle says which, without color.
private struct PickRow: View {
    let title: String, chosen: Bool, action: () -> Void
    init(_ title: String,chosen: Bool,action: @escaping () -> Void) { self.title = title; self.chosen = chosen; self.action = action }
    var body: some View {
        Button(action:action) {
            HStack(spacing:14) {
                PickMark(chosen:chosen)
                Text(title).font(.title3.weight(chosen ? .semibold : .regular)).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                    .fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading)
            }
            .padding(.horizontal,16).padding(.vertical,10).frame(minHeight:Metrics.button)
        }
        .buttonStyle(RowStyle())
        .accessibilityLabel(title).accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
private struct PickMark: View {
    let chosen: Bool
    var body: some View { Image(systemName:chosen ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(Theme.accent).accessibilityHidden(true) }
}

// Versions of the text, each a column that takes the touch as a whole. The same value stands in the same
// line in all of them, so the eye compares across.
private struct Versions: View {
    @Environment(AppModel.self) private var model
    let question: Question, columns: [Int], shown: Bool
    private static let gap: CGFloat = 10
    private func picked(_ n: Int) -> Bool { model.choice.picks.text == question.texts[n].mark }
    var body: some View {
        Grid(alignment:.topLeading,horizontalSpacing:Self.gap,verticalSpacing:14) {
            GridRow {
                ForEach(columns,id:\.self) { n in
                    Text(question.name(question.texts[n].devices)).font(.headline).foregroundStyle(Theme.ink).fixedSize(horizontal:false,vertical:true).cell()
                }
            }
            .padding(.top,16)
            ForEach(question.differences) { row in
                GridRow { ForEach(columns,id:\.self) { n in ValueCell(row:row,item:question.texts[n].item,value:row.values[n],shown:shown).cell() } }
            }
            GridRow {
                ForEach(columns,id:\.self) { n in
                    HStack(spacing:8) { PickMark(chosen:picked(n)); Text(picked(n) ? "Kept" : "Keep this").font(.body.weight(.semibold)).foregroundStyle(Theme.accent) }.cell()
                }
            }
            .padding(.bottom,16)
        }
        .accessibilityHidden(true)
        .background { sides { _ in Color.clear.slab() } }
        .overlay {
            sides { n in
                let shape = RoundedRectangle(cornerRadius:Metrics.corner,style:.continuous)
                Button { model.choice.picks.text = question.texts[n].mark } label: {
                    shape.strokeBorder(picked(n) ? Theme.accent : .clear,lineWidth:3).contentShape(shape)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children:.ignore)
                .accessibilityLabel("Keep the text from \(question.inside(question.texts[n].devices))")
                .accessibilityValue(spoken(n))
                .accessibilityAddTraits(picked(n) ? [.isButton,.isSelected] : .isButton)
            }
        }
    }
    private func sides(@ViewBuilder _ one: @escaping (Int) -> some View) -> some View {
        HStack(spacing:Self.gap) { ForEach(columns,id:\.self) { n in one(n).frame(maxWidth:.infinity,maxHeight:.infinity) } }
    }
    private func spoken(_ n: Int) -> String {
        question.differences.map { row in
            let value = row.values[n]
            return "\(row.title): \(value.isEmpty ? "empty" : !row.isSecret ? value : shown && row.field?.isProtected != true ? CardWords.spoken(value) : "covered")"
        }.joined(separator:", ")
    }
}
private extension View { func cell() -> some View { frame(maxWidth:.infinity,alignment:.topLeading).padding(.horizontal,14) } }

private struct ValueCell: View {
    let row: Question.Row, item: Item, value: String, shown: Bool
    var body: some View {
        VStack(alignment:.leading,spacing:3) {
            Text(row.title).font(.subheadline).foregroundStyle(Theme.soft)
            if value.isEmpty { Text("Empty").font(.body.italic()).foregroundStyle(Theme.soft) }
            else if row.isSecret && (!shown || row.field?.isProtected == true) {         // a PIN and a Social Security number stay covered here
                let covered = row.field.map { CoveredShape.value(item,$0) } ?? CoveredShape.value
                CoveredNumber(groups:covered.groups,count:covered.count,ending:covered.ending,size:17).frame(minHeight:24)
            } else {
                Text(value).font(row.isSecret ? .system(.title3,design:.monospaced).weight(.medium) : .title3.weight(.medium)).foregroundStyle(Theme.ink)
            }
        }
        .fixedSize(horizontal:false,vertical:true)
        .accessibilityElement(children:.ignore).accessibilityLabel(row.title)
        .accessibilityValue(value.isEmpty ? "empty" : !row.isSecret ? value : shown && row.field?.isProtected != true ? CardWords.spoken(value) : "covered")
    }
}

// A picture there is a question about, as it is: nobody can choose between drawings. It is gone from memory with the page or a lock.
private struct OfferedPicture: View {
    @Environment(AppModel.self) private var model
    @State private var picture: Decoded?
    let item: Item, question: Question, photo: Question.Photo
    var body: some View {
        let title = item.title(of:photo.info), from = question.words(about:photo)
        Button { model.view(photo.info.id,of:item.id) } label: {
            VStack(alignment:.leading,spacing:8) {
                Color.clear.aspectRatio(1.586,contentMode:.fit).frame(maxWidth:.infinity)
                    .overlay {
                        if let file = photo.info.file { FileSign(symbol:file.kind.symbol,words:"\(file.kind.words), \(file.sizeWords)") }
                        else if let picture = picture { Image(uiImage:picture.image).resizable().scaledToFit() }
                        else { Likeness(item,photo.info.side == .back ? .back : .front).opacity(0.5) }
                    }
                    .clipShape(RoundedRectangle(cornerRadius:12,style:.continuous))
                VStack(alignment:.leading,spacing:2) {
                    Text(title).font(.body.weight(.semibold)).foregroundStyle(Theme.accent)
                    Text(from).font(.subheadline).foregroundStyle(Theme.ink).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                }
                .padding(.horizontal,6)
            }
            .padding(10).frame(maxWidth:.infinity,alignment:.leading)
            .slab()
            .contentShape([.interaction,.accessibility],RoundedRectangle(cornerRadius:Metrics.corner,style:.continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children:.ignore).accessibilityLabel("\(item.label(of:photo.info)), \(from)").accessibilityHint(photo.info.isPicture ? "Fills the screen" : "Opens it").accessibilityAddTraits(.isButton)
        .onChange(of:model.isOpen) { _,open in if !open { picture = nil } }
        .task(id:model.isOpen) {
            guard model.isOpen, picture == nil, photo.info.isPicture, let data = try? await model.photo(photo.info.id), let next = try? await Decoded.make(data,longest:900), model.isOpen else { return }
            picture = next
        }
    }
}
