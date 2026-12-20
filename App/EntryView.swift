import SwiftUI

// Share Entry, on the iPhone, the iPad and the Mac. The sender chooses what goes, hands the sealed file to AirDrop, then
// shows the one-time code. The other device scans or types that code, shows what will be added, and adds it as new.
struct EntryPage: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let desk = model.entry
        VStack(spacing:0) {
            ScrollView {
                VStack(alignment:.leading,spacing:0) { content(desk) }
                    .padding(.horizontal,Metrics.gap).padding(.top,28).padding(.bottom,Metrics.gap)
                    .column()
            }
            BottomBar { buttons(desk) }
        }
        .paper()
        // Again after an unlock: an entry that came while the app was locked is checked once the vault is open.
        .task(id:desk.page == .receive && model.isOpen) { if desk.page == .receive { await model.beginReceiving() } }
    }
    @ViewBuilder private func content(_ desk: EntryDesk) -> some View {
        switch desk.stage {
        case .choosing, .sealing:
            heading("Share Entry",model.item(desk.sending ?? UUID())?.shownTitle ?? "")
            EntryChoices()
            note("person.2","The copy becomes theirs. Later changes are not sent, and it cannot be taken back.")
            note("dot.radiowaves.left.and.right","Choose AirDrop and their device. Then this screen shows a code, and they scan it with TouchSafe.")
            problem(desk)
        case .handing(let file):
            heading("Choose AirDrop","Then choose their device. The code that opens it comes next, on this screen.")
            EntryHandover(file:file)
        case .code:
            if let key = desk.key { EntryCode(key:key) }
        case .scanning, .typing, .opening:
            heading("Add a Shared Entry",desk.stage == .typing ? "Type the code that is under the QR code on their screen." : "Scan the QR code on their screen.")
            if desk.stage == .typing { EntryTyping() } else { EntryCamera().padding(.top,8) }
            problem(desk)
        case .preview, .adding:
            if case .preview(let entry) = desk.stage { EntryPreview(entry:entry) } else { heading("Adding\u{2026}","") }
            problem(desk)
        case .refused(let words):
            heading("This Entry Was Not Added",words)
        }
    }
    @ViewBuilder private func buttons(_ desk: EntryDesk) -> some View {
        switch desk.stage {
        case .choosing, .sealing:
            BigButton("Cancel",kind:.plain) { model.closeEntry() }
            BigButton("Share",symbol:"square.and.arrow.up",busy:desk.stage == .sealing) { Task { await model.sealEntry() } }
        case .handing: BigButton("Cancel",kind:.plain) { model.closeEntry() }
        case .code: BigButton("Done",symbol:"checkmark") { model.closeEntry() }
        case .scanning:
            BigButton("Cancel",kind:.plain) { model.closeEntry() }
            BigButton("Type the Code",kind:.plain) { model.typeEntryCode() }
        case .typing, .opening:
            BigButton("Cancel",kind:.plain) { model.closeEntry() }
            BigButton("Open",symbol:"lock.open",busy:desk.stage == .opening) { Task { await model.openTypedCode() } }
        case .preview, .adding:
            BigButton("Cancel",kind:.plain) { model.closeEntry() }
            BigButton("Add to TouchSafe",busy:desk.stage == .adding) { Task { await model.addEntry() } }
        case .refused: BigButton("OK") { model.closeEntry() }
        }
    }
    private func heading(_ title: String,_ text: String) -> some View {
        VStack(alignment:.leading,spacing:8) {
            Text(title).font(.largeTitle.bold()).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            if !text.isEmpty { Text(text).font(.title3).foregroundStyle(Theme.soft) }
        }
        .fixedSize(horizontal:false,vertical:true)
        .frame(maxWidth:.infinity,alignment:.leading)
        .padding(.bottom,20)
    }
    private func note(_ symbol: String,_ text: String) -> some View {
        Label { Text(text).fixedSize(horizontal:false,vertical:true) } icon: { Image(systemName:symbol).foregroundStyle(Theme.accent).frame(minWidth:30) }
            .font(.body).foregroundStyle(Theme.ink)
            .frame(maxWidth:.infinity,alignment:.leading)
            .padding(.top,18)
            .accessibilityElement(children:.combine)
    }
    @ViewBuilder private func problem(_ desk: EntryDesk) -> some View {
        if let words = desk.problem { ProblemLabel(words).padding(.top,18).accessibilityIdentifier("problem") }
    }
}

// What goes: the text always, the pictures and files unless taken out, a PIN or a Social Security number only when
// ticked. The pictures and files of a Social Security card show its number, so they start out not ticked.
private struct EntryChoices: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var desk = model.entry
        VStack(alignment:.leading,spacing:0) {
            Text("What goes").sectionTitle()
            VStack(spacing:0) {
                row("Text","Title, numbers and notes",on:true,fixed:true) {}
                let guards = model.item(desk.sending ?? UUID())?.guardsPictures == true
                if desk.pictureCount > 0 {
                    Hairline().padding(.leading,60)
                    row("Pictures",count(desk.pictureCount,"picture",guards,desk.choice.pictures),on:desk.choice.pictures) { desk.choice.pictures.toggle() }
                }
                if desk.fileCount > 0 {
                    Hairline().padding(.leading,60)
                    row("Files",count(desk.fileCount,"file",guards,desk.choice.files),on:desk.choice.files) { desk.choice.files.toggle() }
                }
                ForEach(desk.guarded,id:\.name) { one in
                    Hairline().padding(.leading,60)
                    let on = desk.choice.guarded.contains(one.name)
                    row(one.title,on ? "Goes along" : "Stays here unless you tick it",on:on) {
                        if on { desk.choice.guarded.remove(one.name) } else { desk.choice.guarded.insert(one.name) }
                    }
                }
            }
            .slab()
            .disabled(desk.stage != .choosing)
        }
    }
    private func count(_ n: Int,_ thing: String,_ guards: Bool,_ on: Bool) -> String {
        let words = n == 1 ? "1 \(thing)" : "\(n) \(thing)s"
        return guards && !on ? "\(words), with the number. Stays here unless you tick it" : words
    }
    // The whole row is the target.
    private func row(_ title: String,_ text: String,on: Bool,fixed: Bool = false,_ action: @escaping () -> Void) -> some View {
        Button(action:action) {
            HStack(spacing:14) {
                Image(systemName:on ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(fixed ? Theme.soft : Theme.accent).frame(minWidth:30)
                VStack(alignment:.leading,spacing:2) {
                    Text(title).font(.title3.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text(text).font(.body).foregroundStyle(Theme.soft)
                }
                .fixedSize(horizontal:false,vertical:true)
                .frame(maxWidth:.infinity,alignment:.leading)
            }
            .padding(.horizontal,16).padding(.vertical,12)
            .frame(minHeight:68)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!fixed)
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(title)
        .accessibilityValue(fixed ? "Always goes" : on ? "Ticked" : "Not ticked")
        .accessibilityAddTraits(fixed ? [] : .isButton)
    }
}

// The one-time code, large, and the same key to type under it.
struct EntryCode: View {
    @Environment(\.dynamicTypeSize) private var size
    @State private var image: CGImage?
    let key: EntryKey
    var body: some View {
        VStack(spacing:0) {
            Text("Show This Code").font(.largeTitle.bold()).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            Text("Scan this with TouchSafe on their device").font(.title3).foregroundStyle(Theme.soft).multilineTextAlignment(.center).padding(.top,8)
            Group {
                if let image { Image(decorative:image,scale:1).interpolation(.none).resizable().scaledToFit() } else { Color.white }
            }
            .padding(14)
            .background(.white,in:RoundedRectangle(cornerRadius:Metrics.corner,style:.continuous))
            .frame(maxWidth:360).aspectRatio(1,contentMode:.fit)
            .padding(.top,22)
            .accessibilityElement()
            .accessibilityLabel("QR code of this share")
            .accessibilityIdentifier("entry code")
            Text("No camera there? They can type this:").font(.body).foregroundStyle(Theme.soft).multilineTextAlignment(.center).padding(.top,24)
            let groups = key.typed, perRow = size.isAccessibilitySize ? 2 : 5
            VStack(spacing:6) {
                ForEach(Array(stride(from:0,to:groups.count,by:perRow)),id:\.self) { start in
                    Text(groups[start..<min(start+perRow,groups.count)].joined(separator:" ")).font(.system(.title3,design:.monospaced).weight(.medium))
                }
            }
            .foregroundStyle(Theme.ink).padding(.top,8)
            .accessibilityElement(children:.combine).accessibilityLabel("Code to type")
            Label("It works once. Done erases it here.",systemImage:"lock").font(.body).foregroundStyle(Theme.soft).padding(.top,20)
        }
        .frame(maxWidth:.infinity)
        .fixedSize(horizontal:false,vertical:true)
        .task(id:key.share) { let code = key.code; image = await Task.detached(priority:.userInitiated) { QRCode.image(code) }.value }
    }
}

// The code by hand. Spaces, dashes and the case do not matter.
private struct EntryTyping: View {
    @Environment(AppModel.self) private var model
    @FocusState private var typing: Bool
    var body: some View {
        @Bindable var desk = model.entry
        VStack(alignment:.leading,spacing:8) {
            TextField("Code",text:$desk.typed,axis:.vertical)
                .font(.system(.title3,design:.monospaced))
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .lineLimit(2...4)
                .padding(14)
                .frame(minHeight:Metrics.target)
                .background(Theme.field,in:RoundedRectangle(cornerRadius:14,style:.continuous))
                .focused($typing)
                .onSubmit { Task { await model.openTypedCode() } }
            Text("52 letters and digits, in groups of four").font(.body).foregroundStyle(Theme.soft)
            BigButton("Scan Instead",symbol:"qrcode.viewfinder",kind:.plain) { model.scanEntryCode() }.padding(.top,12)
        }
        .onAppear { typing = true }
    }
}

// What will be added, before anything is: its name, its values with the numbers covered, and its pictures.
private struct EntryPreview: View {
    let entry: OpenedEntry
    var body: some View {
        let item = entry.item
        VStack(alignment:.leading,spacing:0) {
            Text("Add This Entry?").font(.largeTitle.bold()).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            Text("It is added as a new item. Nothing you have changes.").font(.title3).foregroundStyle(Theme.soft).padding(.top,8).padding(.bottom,20)
            VStack(alignment:.leading,spacing:0) {
                VStack(alignment:.leading,spacing:2) {
                    Text(item.kind.long).font(.subheadline).foregroundStyle(Theme.soft)
                    Text(item.shownTitle).font(.title2.bold()).foregroundStyle(Theme.ink)
                }
                .padding(16).frame(maxWidth:.infinity,alignment:.leading)
                ForEach(item.lines) { line in
                    Hairline().padding(.leading,16)
                    VStack(alignment:.leading,spacing:3) {
                        Text(line.title).font(.subheadline).foregroundStyle(Theme.soft)
                        if line.field.isSecret { CoveredNumber(groups:1,count:4,ending:line.field == .number ? item.ending : nil,size:18).frame(minHeight:24) }
                        else { Text(line.value).font(.title3.weight(.medium)).foregroundStyle(Theme.ink).fixedSize(horizontal:false,vertical:true) }
                    }
                    .padding(.horizontal,16).padding(.vertical,12).frame(maxWidth:.infinity,alignment:.leading)
                    .accessibilityElement(children:.ignore).accessibilityLabel(line.field.isSecret ? "\(line.title), covered" : "\(line.title): \(line.value)")
                }
            }
            .slab()
            let pictures = entry.pictures.filter { $0.file == nil }, files = entry.pictures.compactMap(\.file)
            if !pictures.isEmpty {
                Text(pictures.count == 1 ? "1 picture" : "\(pictures.count) pictures").sectionTitle().padding(.top,Metrics.gap)
                LazyVGrid(columns:[GridItem(.flexible(),spacing:10),GridItem(.flexible(),spacing:10)],spacing:10) {
                    ForEach(Array(pictures.enumerated()),id:\.offset) { _,picture in EntryThumb(picture:picture,kind:item.kind) }
                }
            }
            // A file is not opened here: only its name, what it is and its size.
            if !files.isEmpty {
                Text(files.count == 1 ? "1 file" : "\(files.count) files").sectionTitle().padding(.top,Metrics.gap)
                VStack(spacing:0) {
                    ForEach(Array(files.enumerated()),id:\.offset) { n,file in
                        if n > 0 { Hairline().padding(.leading,76) }
                        HStack(spacing:14) {
                            FileSign(symbol:file.kind.symbol,words:file.kind.words,small:true).frame(width:48,height:48)
                            VStack(alignment:.leading,spacing:2) {
                                Text(file.name).font(.title3.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2).truncationMode(.middle)
                                Text("\(file.kind.words), \(file.sizeWords)").font(.body).foregroundStyle(Theme.soft)
                            }
                            .frame(maxWidth:.infinity,alignment:.leading)
                        }
                        .padding(.horizontal,16).padding(.vertical,12).frame(minHeight:68)
                        .accessibilityElement(children:.ignore).accessibilityLabel("\(file.name), \(file.kind.words), \(file.sizeWords)")
                    }
                }
                .slab()
            }
        }
    }
}

private struct EntryThumb: View {
    @State private var image: CGImage?
    let picture: EntryPicture, kind: Kind
    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            Color.clear.aspectRatio(CGFloat(max(1,picture.width))/CGFloat(max(1,picture.height)),contentMode:.fit)
                .overlay { if let image { Image(decorative:image,scale:1).resizable().scaledToFit() } }
                .clipShape(RoundedRectangle(cornerRadius:12,style:.continuous))
            Text(kind.title(of:picture.side)).font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
        }
        .padding(8).slab()
        .accessibilityElement(children:.ignore).accessibilityLabel("\(kind.title(of:picture.side)) picture")
        .task { let jpeg = picture.jpeg; image = await Task.detached(priority:.userInitiated) { try? PictureEdit.upright(jpeg,longest:600) }.value }
    }
}

// Below the pictures of an item's page: not one of the big tiles, which are for what is done every day.
struct ShareEntryButton: View {
    @Environment(AppModel.self) private var model
    let item: Item
    var body: some View {
        BigButton("Share Entry",symbol:"person.2",kind:.plain) { model.openShareEntry(item.id) }
            .padding(.top,40)
    }
}
