import SwiftUI

// One thing: its front picture, or a drawing, in the light of its own color, its number, what can be done with it,
// and then the rest. One button uncovers everything that is covered.
struct PageView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.dynamicTypeSize) private var size
    @State private var room = CGSize(width:400,height:800)
    @State private var light: PictureLight?         // of the front picture
    let id: UUID
    // What the page has room for: one hand wide, an upright iPad, or an iPad on its side.
    enum Shape { case narrow, tall, side }
    private var shape: Shape {
        if width != .regular || size.isAccessibilitySize || room.height < 640 { return .narrow }       // or a low window
        return room.width >= 720 && room.width > room.height*0.8 ? .side : .tall
    }
    private var shown: Bool { model.uncovered == id }
    var body: some View {
        ScrollView { if let item = model.item(id) { page(item) } }
            .background(SwipeBack())
            .background(alignment:.top) { if let item = model.item(id) { glow(item) } }
            .paper()
            .onGeometryChange(for:CGSize.self) { $0.size } action: { room = $0 }
            .safeAreaInset(edge:.top,spacing:0) { bar }
    }
    private var pictured: Bool { model.item(id)?.photos.isEmpty == false }
    private var bar: some View {
        HStack {
            if width != .regular { TopButton("All Items",symbol:"chevron.left",solid:pictured) { model.path = [] } }
            Spacer()
            if model.item(id) != nil { TopButton("Edit",words:"Edit",solid:pictured) { model.edit(id) } }
        }
        .padding(.horizontal,Metrics.gap).padding(.vertical,4)
        .frame(minHeight:Metrics.target+8)
    }
    private func glow(_ item: Item) -> some View {
        let color = light.map(Theme.light) ?? Likeness.colors(item).light
        return LinearGradient(colors:[color.opacity(0.30),color.opacity(0)],startPoint:.top,endPoint:.bottom)
            .frame(height:shape == .narrow ? 420 : 620).ignoresSafeArea().accessibilityHidden(true)
    }
    @ViewBuilder private func page(_ item: Item) -> some View {
        let shape = shape, notes = item.lines.filter { $0.field == .notes }
        if shape == .side, !item.photos.isEmpty {
            // The card and its values beside its pictures.
            HStack(alignment:.top,spacing:32) {
                VStack(spacing:0) { QuestionLine(item:item); head(item,shape); Details(item:item,shown:shown).padding(.top,24); PersonShareButton(item:item); DeleteButton(item:item) }.frame(maxWidth:.infinity)
                VStack(spacing:0) { PhotoTiles(item:item,columns:1); Notes(item:item,lines:notes) }.frame(maxWidth:.infinity).padding(.top,-20)
            }
            .padding(.horizontal,32).padding(.vertical,Metrics.gap)
            .frame(maxWidth:1040).frame(maxWidth:.infinity)
        } else {
            let one = item.photos.count == 1 || size.isAccessibilitySize
            let pictures = PhotoTiles(item:item,columns:one ? 1 : 2)
            VStack(spacing:0) {
                QuestionLine(item:item)
                head(item,shape)
                // A card is mostly its values, and a document is mostly its picture.
                if !item.valuesFirst { pictures.padding(.top,shape == .narrow ? 0 : 8) }
                Details(item:item,shown:shown).padding(.top,shape == .narrow ? Metrics.gap : 24)
                if item.valuesFirst { pictures.padding(.top,shape == .narrow ? 0 : 8) }
                Notes(item:item,lines:notes).padding(.top,shape == .narrow ? 0 : 8)
                PersonShareButton(item:item)
                DeleteButton(item:item)
            }
            .padding(.horizontal,Metrics.gap).padding(.bottom,Metrics.gap)
            .padding(.top,shape == .narrow ? 0 : 20)
            .column()
        }
    }
    @ViewBuilder private func head(_ item: Item,_ shape: Shape) -> some View {
        let tall = item.kind == .passport || item.kind == .note
        Picture(item.front,model.unveils(item) ? Previews.page : Previews.veiled) { Likeness(item).lying(2) } loaded: { light = item.front.flatMap { model.previews.light($0.id) } }
            .veiled(item)
            .frame(height:(tall ? 126 : 116)*(shape == .narrow ? 1 : shape == .tall ? 2.1 : 1.9))
            .onChange(of:item.front) { light = nil }
        Text(item.shownTitle).font(shape == .narrow ? .title.bold() : .largeTitle.bold()).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
            .fixedSize(horizontal:false,vertical:true)
            .accessibilityAddTraits(.isHeader).padding(.top,shape == .narrow ? 16 : 26)
        if item.hasExpired { Late(date:item[.expires]).padding(.top,6) }
        else if !item[.name].isEmpty {
            Text(item[.name]).font(shape == .narrow ? .body : .title3).foregroundStyle(Theme.soft).multilineTextAlignment(.center).padding(.top,2)
                .accessibilityLabel("\(item.title(.name)): \(item[.name])")
        }
        if item.kind == .socialSecurity { ProtectedHead(item:item).padding(.top,shape == .narrow ? 4 : 14) } else {
            if let number = item.lines.first(where:{ $0.field == .number }) {
                NumberLine(item:item,line:number,shown:shown,toggle:toggle).padding(.top,shape == .narrow ? 4 : 14)
            }
            Actions(item:item,shown:shown,toggle:toggle).padding(.top,shape == .narrow ? 4 : 14)
        }
    }
    private func toggle() { withAnimation(still ? nil : .snappy(duration:0.25)) { model.toggleCover(id) } }
}


// Small while it is covered. Uncovered it takes the whole width in the same place. Nothing below
// it moves, so the button that covers it again is still under the finger. A number without an end
// that may be seen is nothing but dots, so it says what it is.
struct NumberLine: View {
    @Environment(\.dynamicTypeSize) private var size
    let item: Item, line: Line, shown: Bool, toggle: () -> Void
    private static let height: CGFloat = 60, gap: CGFloat = 13
    private var groups: [String] { item.ending == nil ? line.value.split(separator:" ").map(String.init) : CardWords.groups(line.value) }
    // A bank account says its type over the number: "Checking account".
    private var label: String? {
        let type = CardWords.edges(item[.accountType])
        if item.kind == .bank, !type.isEmpty { return type.localizedCaseInsensitiveContains("account") ? type : "\(type) account" }
        return item.ending == nil || size.isAccessibilitySize ? line.title : nil
    }
    var body: some View {
        Button(action:toggle) {
            VStack(spacing:0) {
                if let label { Text(label).font(.subheadline).foregroundStyle(Theme.soft).padding(.top,10) }
                number.frame(maxWidth:.infinity,minHeight:label != nil && item.ending == nil ? 48 : Self.height)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .covered(line,shown:shown)
    }
    @ViewBuilder private var number: some View {
        if shown && size.isAccessibilitySize {
            VStack(spacing:0) { ForEach(Array((item.ending == nil ? groups : CardWords.rows(line.value,most:9)).enumerated()),id:\.offset) { digits($1,$1.count > 9 ? 34 : 52) } }
        } else if shown {
            GeometryReader { space in
                // A monospaced digit is 0.602 of its size wide.
                let room = space.size.width-12-Self.gap*CGFloat(groups.count-1), count = max(1,groups.joined().count)
                HStack(spacing:Self.gap) { ForEach(Array(groups.enumerated()),id:\.offset) { digits($1,min(46,room/(0.605*CGFloat(count)))) } }
                    .frame(width:space.size.width,height:space.size.height)
            }
        } else {
            // The same dots for every number of its kind, so they do not say how long it is.
            let covered = CoveredShape.head(item)
            CoveredNumber(groups:covered.ending != nil && size.isAccessibilitySize ? 1 : covered.groups,count:covered.count,ending:covered.ending,size:22)
        }
    }
    private func digits(_ text: String,_ size: CGFloat) -> some View {
        Text(text).font(.system(size:size,weight:.medium,design:.monospaced)).foregroundStyle(Theme.ink).lineLimit(1).fixedSize()
    }
}

extension View {
    // What VoiceOver says. The value is only there when the eye can see it, too.
    func covered(_ line: Line,shown: Bool) -> some View {
        accessibilityElement(children:.ignore)
            .accessibilityLabel(shown ? line.title : "\(line.title), covered")
            .accessibilityValue(shown ? line.spoken : "")
            .accessibilityHint(shown ? "Covers it" : "Shows it")
            .accessibilityAddTraits(.isButton)
    }
}

private struct Actions: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    let item: Item, shown: Bool, toggle: () -> Void
    // Show is there for whatever is covered, also for a code without a number. A PIN has its own.
    private var hasSecret: Bool { item.lines.contains { $0.field.isSecret && !$0.field.isProtected } }
    private var main: Field? { item.headCopy }
    var body: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing:10)) : AnyLayout(HStackLayout(spacing:10))
        layout {
            if let main = main {
                let done = model.copied == .init(item:item.id,field:main)
                Button { model.copy(main,of:item) } label: { label(done ? "Copied" : main == .vin ? "Copy VIN" : "Copy",done ? "checkmark" : "doc.on.doc") }
                    .buttonStyle(HeadTile(main:true)).accessibilityLabel(done ? "Copied" : "Copy \(item.title(main))")
            }
            if hasSecret { Button(action:toggle) { label(shown ? "Cover" : "Show",shown ? "eye.slash" : "eye") }.buttonStyle(HeadTile()) }
            if item.photos.contains(where:{ !$0.newer }) {
                Button { Task { await model.share(item) } } label: { label("Share","square.and.arrow.up") }
                    .buttonStyle(HeadTile()).accessibilityLabel(item.files.isEmpty ? "Share Picture" : "Share")
                    .background { if model.viewing == nil { ShareAnchor(sharing:model.sharing) { model.sharing = nil } } }
            }
        }
    }
    private func label(_ title: String,_ symbol: String) -> some View {
        let big = size.isAccessibilitySize, layout = big ? AnyLayout(HStackLayout(spacing:12)) : AnyLayout(VStackLayout(spacing:5))
        return layout {
            Image(systemName:symbol).font(big ? .callout.weight(.semibold) : .system(size:22,weight:.semibold)).frame(height:26)      // the word makes the height, so all three are the same
            Text(title).font(.callout.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
        }
    }
}

struct HeadTile: ButtonStyle {
    var main = false
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius:Metrics.corner,style:.continuous)
        return configuration.label
            .padding(.horizontal,8).padding(.vertical,10)
            .frame(maxWidth:.infinity,minHeight:72)
            .foregroundStyle(main ? .white : Theme.accent)
            .background(main ? Theme.fill : Theme.raised,in:shape)
            .contentShape(shape)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .hoverEffect(.highlight)
    }
}

// Short values stand beside each other, as they do on a card, long ones alone (see Item.valueRows). Each is one
// target that copies it. A PIN is shown only after Face ID or Touch ID, and never copied.
struct Details: View {
    @Environment(\.dynamicTypeSize) private var size
    let item: Item, shown: Bool
    var body: some View {
        let rows = item.valueRows(largest:size.isAccessibilitySize), lines = Dictionary(uniqueKeysWithValues:item.lines.map { ($0.field,$0) })
        if !rows.isEmpty {
            VStack(spacing:0) {
                ForEach(Array(rows.enumerated()),id:\.offset) { i,row in
                    if i > 0 { Hairline().padding(.leading,16) }
                    HStack(spacing:0) {
                        ForEach(Array(row.enumerated()),id:\.offset) { j,field in
                            if j > 0 { Rectangle().fill(Theme.hairline).frame(width:1).padding(.vertical,12) }
                            if let line = lines[field] {
                                if field.isProtected { ProtectedCell(item:item,line:line) } else { LineRow(item:item,line:line,shown:shown) }
                            }
                        }
                    }
                    .fixedSize(horizontal:false,vertical:true)
                }
            }
            .slab()
        }
    }
}

struct Notes: View {
    let item: Item, lines: [Line]
    var body: some View {
        if !lines.isEmpty { VStack(spacing:0) { ForEach(lines) { LineRow(item:item,line:$0,shown:true) } }.fixedSize(horizontal:false,vertical:true).slab().padding(.top,Metrics.gap) }
    }
}

private struct LineRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.openURL) private var open
    let item: Item, line: Line, shown: Bool
    private var hidden: Bool { line.field.isSecret && !shown }
    // Only an iPhone can call. An iPad and a Mac copy it.
    private var dial: URL? { line.field == .phone && Device.now == .phone ? item.dial : nil }
    var body: some View {
        let done = model.copied == .init(item:item.id,field:line.field)
        if let url = dial {
            // The number calls, and its own button beside it copies.
            HStack(spacing:0) {
                Button { open(url) } label: { content(AnyView(Image(systemName:"phone.fill").font(.callout).foregroundStyle(Theme.accent))) }
                    .buttonStyle(RowStyle())
                    .accessibilityElement(children:.ignore)
                    .accessibilityLabel("Call \(line.title)").accessibilityValue(line.spoken).accessibilityAddTraits(.isButton)
                Rectangle().fill(Theme.hairline).frame(width:1).padding(.vertical,12)
                Button { model.copy(line.field,of:item) } label: { sign(done).frame(width:Metrics.target+12).frame(maxHeight:.infinity).frame(minHeight:70).contentShape(Rectangle()) }
                    .buttonStyle(RowStyle())
                    .accessibilityElement(children:.ignore)
                    .accessibilityLabel(done ? "Copied \(line.title)" : "Copy \(line.title)").accessibilityValue(line.spoken).accessibilityAddTraits(.isButton)
            }
            .fixedSize(horizontal:false,vertical:true)
        } else {
            Button { model.copy(line.field,of:item) } label: { content(AnyView(sign(done))) }
                .buttonStyle(RowStyle())
                .accessibilityElement(children:.ignore)
                .accessibilityLabel(done ? "Copied \(line.title)" : "Copy \(line.title)")
                .accessibilityValue(hidden ? "covered" : line.spoken)
                .accessibilityAddTraits(.isButton)
        }
    }
    private func content(_ mark: AnyView) -> some View {
        Group {
            // In the largest letters the sign stands beside the name, and the value has the whole width.
            if size.isAccessibilitySize {
                VStack(alignment:.leading,spacing:3) {
                    HStack(alignment:.firstTextBaseline,spacing:8) { title.frame(maxWidth:.infinity,alignment:.leading); mark }
                    value
                }
            } else {
                HStack(spacing:8) {
                    // The value at the foot, so two values beside each other stand on one line when one name takes two.
                    VStack(alignment:.leading,spacing:3) { title; Spacer(minLength:0); value }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
                    mark
                }
            }
        }
        .padding(.horizontal,16).padding(.vertical,12)
        .frame(maxHeight:.infinity)
        .frame(minHeight:70)
    }
    private var title: some View {
        Text(line.title).font(.subheadline).foregroundStyle(Theme.soft).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
    }
    @ViewBuilder private var value: some View {
        if hidden { CoveredNumber(groups:1,count:CoveredShape.value.count,ending:nil,size:20).frame(minHeight:24) }      // never its length
        else if [.expires,.issued,.born].contains(line.field) { Text(line.value).wholeDate().font(font).foregroundStyle(Theme.ink) }
        else { Text(line.value).font(font).foregroundStyle(Theme.ink).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true) }
    }
    @ViewBuilder private func sign(_ done: Bool) -> some View {
        if done { Image(systemName:"checkmark").font(.title3.weight(.semibold)).foregroundStyle(Theme.accent) }
        else { Image(systemName:"doc.on.doc").font(.callout).foregroundStyle(Theme.accent) }
    }
    private var font: Font {
        switch line.field {
        case .code, .code2, .phone, .routing, .wireRouting, .swift, .iban, .vin, .plate: return .system(.title3,design:.monospaced).weight(.medium)
        case .notes, .text: return .body
        default: return .title3.weight(.medium).monospacedDigit()
        }
    }
}

// The pictures themselves, each whole and in its own shape, and the files beside them in the same places. One touch
// fills the screen with a picture, or opens a file in Apple's viewer.
struct PhotoTiles: View {
    @Environment(AppModel.self) private var model
    let item: Item, columns: Int
    // One shape for the places of all of them, so they line up. A tall picture gets a square place.
    private var ratio: CGFloat { max(1,item.pictures.map { CGFloat($0.width)/CGFloat(max(1,$0.height)) }.min() ?? CardPicture.cardRatio) }
    var body: some View {
        if !item.photos.isEmpty {
            VStack(alignment:.leading,spacing:0) {
                Text("Pictures & files").sectionTitle()
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10,alignment:.top),count:columns),spacing:10) {
                    ForEach(item.photos) { photo in
                        let place = model.place(photo.id)
                        // A veiled one asks for Face ID or Touch ID first, and then stands unveiled with the number. A file of
                        // such an item opens only after the same question.
                        Button { if model.unveils(item) { model.view(photo.id,of:item.id) } else { Task { await model.reveal(.ssn,of:item) } } } label: {
                            VStack(spacing:0) {
                                Color.clear.aspectRatio(ratio,contentMode:.fit).frame(maxWidth:.infinity)
                                    .overlay {
                                        if photo.isPicture { Picture(photo,model.unveils(item) ? Previews.page : Previews.veiled) { Likeness(item,item.kind == .passport ? .inside : photo.side == .back ? .back : .front) }.veiled(item) }
                                        else if let file = photo.file { FileSign(symbol:file.kind.symbol,words:file.kind.words) }
                                        else { FileSign(symbol:"questionmark.square.dashed",words:"Update to open it") }
                                    }
                                HStack {
                                    VStack(alignment:.leading,spacing:0) {
                                        Text(item.title(of:photo)).font(.body.weight(.semibold)).lineLimit(2).truncationMode(.middle)
                                        if let file = photo.file { Text(file.sizeWords).font(.callout).foregroundStyle(Theme.soft) }
                                        if let place { Text(place.words).font(.callout).foregroundStyle(Theme.soft).fixedSize(horizontal:false,vertical:true) }
                                    }
                                    Spacer()
                                    if !photo.newer { Image(systemName:photo.isPicture ? "arrow.up.left.and.arrow.down.right" : "eye").font(.body.weight(.semibold)) }
                                }
                                .foregroundStyle(Theme.accent)
                                .padding(.horizontal,8).padding(.bottom,place == nil && photo.file == nil ? 0 : 10).frame(minHeight:44)
                            }
                            .padding([.horizontal,.top],8)
                            .slab()
                            // What is cut off at the edge would still take touches.
                            .contentShape([.interaction,.accessibility],RoundedRectangle(cornerRadius:Metrics.corner,style:.continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(photo.newer)
                        .accessibilityElement(children:.ignore)
                        .accessibilityLabel(item.label(of:photo))
                        .accessibilityValue([photo.file.map { "\($0.kind.words), \($0.sizeWords)" },place?.words,photo.newer ? "Update TouchSafe to open it" : nil].compactMap { $0 }.joined(separator:", "))
                        .accessibilityHint(photo.newer ? "" : !model.unveils(item) ? "Shows it after \(model.unlockName)" : photo.isPicture ? "Fills the screen" : "Opens it")
                        .accessibilityAddTraits(photo.newer ? [] : .isButton)
                        .accessibilityIdentifier(photo.isPicture ? "page picture" : "page file")
                    }
                }
            }
        }
    }
}

// What stands for a file: the sign of its kind, large and calm, and in words what it is.
struct FileSign: View {
    let symbol: String, words: String
    var small = false               // a row has room for the sign alone
    var body: some View {
        VStack(spacing:8) {
            Image(systemName:symbol).font(.system(size:small ? 24 : 40,weight:.regular)).symbolRenderingMode(.hierarchical)
            if !small { Text(words).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7) }
        }
        .foregroundStyle(Theme.accent)
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .background(Theme.quiet,in:RoundedRectangle(cornerRadius:14,style:.continuous))
        .accessibilityHidden(true)
    }
}
