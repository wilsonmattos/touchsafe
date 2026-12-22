import SwiftUI

// The pages of sharing that lie over everything, on the iPhone, the iPad and the Mac: Share on an item's page, the 6-word check
// of a card that came as a file, and a share that came in. What they do is in Core/PeopleModel.swift.
struct PeoplePages: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        switch model.people.page {
        case .share(let id): ShareItemView(id:id)
        case .card: CardCheckView()
        case .received: ReceivedView()
        case .people, nil: Color.clear
        }
    }
}

// Share on an item's page: what goes, then the person. The file then goes to the share sheet, and the page counts down the
// 5 minutes that the copy stays here. The person has 24 hours to open it, which the words above the clock say.
struct ShareItemView: View {
    @Environment(AppModel.self) private var model
    let id: UUID
    private var desk: PeopleDesk { model.people }
    var body: some View {
        let title = model.item(id)?.shownTitle ?? "Item"
        SharePage(desk.outgoing == nil ? "Share via TouchSafe" : "Send \(title)") {
            if let to = desk.sharingFor, let file = desk.outgoing {
                Text(PeopleWords.shareNote(to)).pageWords()
                if let ends = desk.ends { Ends(ends:ends) }
                ShareOut(file:file) { model.shareReported(file,$0,closePanel:$1) }
            } else {
                Text(PeopleWords.pickNote).pageWords()
                ShareChoices()
                Text("Who gets it").sectionTitle()
                if desk.book.list.isEmpty {
                    Text(PeopleWords.nobodyToShare).font(.title3).foregroundStyle(Theme.ink).fixedSize(horizontal:false,vertical:true)
                } else {
                    VStack(spacing:0) {
                        ForEach(desk.book.list) { person in
                            if person.id != desk.book.list.first?.id { Hairline().padding(.leading,60) }
                            PeopleRow(person.name,symbol:"person") { Task { await model.share(with:person) } }
                        }
                    }
                    .slab()
                    .disabled(desk.working)
                }
                if desk.working {
                    HStack(spacing:12) { ProgressView(); Text("Sealing it for them").font(.title3).foregroundStyle(Theme.soft) }.accessibilityElement(children:.combine)
                }
            }
            if let problem = desk.problem { ProblemLabel(problem).accessibilityIdentifier("problem") }
        } buttons: {
            BigButton("Cancel",kind:desk.outgoing == nil ? .plain : .main) { model.closeShare() }
        }
        .onChange(of:model.item(id) == nil) { _,gone in if gone { model.closeShare() } }
    }
}

// What goes: the kind, the title and the fields always; the pictures and files unless taken out; the notes, a PIN or a Social
// Security number only when ticked. The pictures and files of a Social Security card show its number, so they start out not ticked.
private struct ShareChoices: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var desk = model.people
        let guards = desk.sending.flatMap { model.item($0) }?.guardsPictures == true
        VStack(alignment:.leading,spacing:0) {
            Text("What goes").sectionTitle()
            VStack(spacing:0) {
                row("Text","The kind, the title and the numbers",on:true,fixed:true) {}
                if desk.pictureCount > 0 {
                    Hairline().padding(.leading,60)
                    row("Pictures",count(desk.pictureCount,"picture",guards,desk.choice.pictures),on:desk.choice.pictures) { desk.choice.pictures.toggle() }
                }
                if desk.fileCount > 0 {
                    Hairline().padding(.leading,60)
                    row("Files",count(desk.fileCount,"file",guards,desk.choice.files),on:desk.choice.files) { desk.choice.files.toggle() }
                }
                if desk.hasNotes {
                    Hairline().padding(.leading,60)
                    row("Notes",desk.choice.notes ? "Go along" : "Stay here unless you tick them",on:desk.choice.notes) { desk.choice.notes.toggle() }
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
            .disabled(desk.working)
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

// How long the copy of the sealed file stays here, on the second. Not how long the share opens, so it says which copy.
private struct Ends: View {
    let ends: Date
    var body: some View {
        TimelineView(.periodic(from:.now,by:1)) { clock in
            let left = max(0,Int(ends.timeIntervalSince(clock.date).rounded(.up)))
            Label("The copy here is erased in \(left/60):\(String(format:"%02d",left%60))",systemImage:"timer")
                .font(.title3.monospacedDigit()).foregroundStyle(Theme.ink)
        }
    }
}

// A card that came as a file: the 6 words, read on a call, and the answer They Match or They Differ. A card that may be answered
// offers Send Your Card Back, and then the words come from both cards. A reply to one of the owner's own cards shows the words
// of both too. Never 6 words on this side alone: the other person has the same on their screen (their card's, or their reply's).
struct CardCheckView: View {
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @FocusState private var typing: Bool
    private var desk: PeopleDesk { model.people }
    private var note: String {
        guard let card = desk.checking else { return PeopleWords.wordsNote }
        if desk.isReply { return PeopleWords.replyNote(card.name) }
        if desk.replyCard != nil { return desk.cardSent ? PeopleWords.sentBackNote(card.name) : PeopleWords.savedBackNote(card.name) }
        return PeopleWords.wordsNote
    }
    var body: some View {
        SharePage("Check the 6 Words") {
            Text(note).pageWords()
            if let card = desk.checking {
                Text("The card of \(card.name)").font(.title2.bold()).foregroundStyle(Theme.ink).fixedSize(horizontal:false,vertical:true)
                Text(PeopleWords.fingerprint(ShareFile.fingerprint(card.signerKeys.sign))).font(.body).foregroundStyle(Theme.soft).fixedSize(horizontal:false,vertical:true)
            }
            // Above the words, so it is seen without scrolling.
            if desk.canReply {
                if desk.book.me == nil {
                    Text(PeopleWords.needName).font(.body).foregroundStyle(Theme.soft).fixedSize(horizontal:false,vertical:true)
                } else {
                    BigButton(PeopleWords.sendBack,symbol:"paperplane",kind:.plain,busy:desk.working) { Task { await model.sendCardBack() } }
                        .disabled(desk.checkWords.isEmpty)      // after the card's own words are found, never before
                    Text(PeopleWords.backNote).font(.body).foregroundStyle(Theme.soft).fixedSize(horizontal:false,vertical:true)
                }
            }
            if desk.replyCard != nil {
                BigButton("Send Again",symbol:"square.and.arrow.up",kind:.plain) { model.sendReplyAgain() }.disabled(desk.cardFile != nil)
                CardSaved()
            }
            WordsCard(words:desk.checkWords)
            // The owner's own label, prefilled from the card.
            Text(PeopleWords.labelNote).font(.body).foregroundStyle(Theme.soft).fixedSize(horizontal:false,vertical:true)
            NameField(label:"Name in your People",typed:$name,typing:$typing)
            if let file = desk.cardFile { ShareOut(file:file) { end,_ in model.cardReported(file,end) } }
            if let problem = desk.problem { ProblemLabel(problem).accessibilityIdentifier("problem") }
        } buttons: {
            BigButton("They Differ",kind:.plain) { Task { await model.cardWordsMatch(false) } }
            BigButton("They Match",symbol:"checkmark",busy:desk.working) { Task { await model.cardWordsMatch(true,name:name) } }
                .disabled(desk.checkWords.isEmpty || ShareRules.tidy(name) == nil)
        }
        .onChange(of:desk.checking?.name,initial:true) { _,given in if let given, name.isEmpty { name = given } }
    }
}

// The card went into a file of the person's own, on the Mac or in Files: it is not on its way until they send it.
struct CardSaved: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if model.people.cardSaved, model.people.cardFile == nil {
            Label(PeopleWords.cardSaved,systemImage:"checkmark.circle.fill").font(.title3).foregroundStyle(Theme.ink).fixedSize(horizontal:false,vertical:true)
        }
    }
}

// A share that opened here: what it is and who sent it. Its values and pictures show once it is added. It never adds a person.
struct ReceivedView: View {
    @Environment(AppModel.self) private var model
    private var desk: PeopleDesk { model.people }
    var body: some View {
        SharePage("Shared With You") {
            if let got = desk.received {
                let item = got.item
                VStack(alignment:.leading,spacing:2) {
                    Text(item.kind.long).font(.subheadline).foregroundStyle(Theme.soft)
                    Text(item.shownTitle).font(.title2.bold()).foregroundStyle(Theme.ink)
                }
                .fixedSize(horizontal:false,vertical:true)
                .padding(16).frame(maxWidth:.infinity,alignment:.leading).slab()
                .accessibilityElement(children:.combine)
                VStack(alignment:.leading,spacing:0) {
                    row("From",got.sender)
                    if got.pictureCount > 0 { Hairline().padding(.leading,16); row("Pictures",got.pictureCount == 1 ? "1 picture" : "\(got.pictureCount) pictures") }
                    if got.fileCount > 0 { Hairline().padding(.leading,16); row("Files",got.fileCount == 1 ? "1 file" : "\(got.fileCount) files") }
                }
                .slab()
                if !got.known { ProblemLabel(PeopleWords.unknownSender) }
                if case .update = got.cardCheck { Text(PeopleWords.updatedBy(got.sender)).font(.body).foregroundStyle(Theme.soft).fixedSize(horizontal:false,vertical:true) }
                Text(PeopleWords.receivedNote).pageWords()
            }
            if let problem = desk.problem { ProblemLabel(problem).accessibilityIdentifier("problem") }
        } buttons: {
            BigButton("Not Now",kind:.plain) { model.closeReceived() }
            BigButton("Add Item",symbol:"plus",busy:desk.working) { Task { await model.addReceived() } }
        }
    }
    private func row(_ name: String,_ value: String) -> some View {
        HStack(alignment:.firstTextBaseline,spacing:12) {
            Text(name).font(.title3).foregroundStyle(Theme.soft)
            Spacer(minLength:8)
            Text(value).font(.title3.weight(.semibold)).foregroundStyle(Theme.ink).multilineTextAlignment(.trailing).fixedSize(horizontal:false,vertical:true)
        }
        .padding(.horizontal,16).padding(.vertical,10).frame(minHeight:Metrics.target)
        .accessibilityElement(children:.combine)
    }
}

// A person's code: their card as a QR code, black on white in dark mode too, or cameras cannot read it.
struct CardCode: View {
    let card: PersonCard
    @State private var image: CGImage?
    var body: some View {
        Group {
            if let image {
                Image(decorative:image,scale:1).interpolation(.none).resizable().scaledToFit()
                    .frame(maxWidth:340).padding(12)
                    .background(.white,in:RoundedRectangle(cornerRadius:Metrics.corner,style:.continuous))
                    .accessibilityElement(children:.ignore).accessibilityAddTraits(.isImage)
                    .accessibilityLabel("Your code. They scan it with TouchSafe.")
                    .accessibilityIdentifier("person code")
            } else { ProgressView().frame(minHeight:240) }
        }
        .frame(maxWidth:.infinity)
        .task(id:card.text) {
            let text = card.text
            image = await Task.detached(priority:.userInitiated) { QRCodec.image(text) }.value
        }
    }
}

// The 6 words, large, numbered, one under the other: read aloud on a call.
struct WordsCard: View {
    let words: [String]
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            if words.isEmpty { HStack(spacing:12) { ProgressView(); Text("Finding the 6 words").font(.title3).foregroundStyle(Theme.soft) }.padding(16) }
            ForEach(Array(words.enumerated()),id:\.offset) { n,word in
                if n > 0 { Hairline().padding(.leading,16) }
                HStack(spacing:16) {
                    Text("\(n+1)").font(.title3.monospacedDigit()).foregroundStyle(Theme.soft).frame(minWidth:24)
                    Text(word).font(.title.weight(.semibold)).foregroundStyle(Theme.ink)
                }
                .padding(.horizontal,16).padding(.vertical,6)
                .frame(maxWidth:.infinity,alignment:.leading)
            }
        }
        .slab()
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(words.isEmpty ? "Finding the 6 words" : "The 6 words: "+words.joined(separator:", "))
    }
}

// Below the details of an item's page: not one of the big tiles, which are for what is done every day. Only where sharing can work.
struct PersonShareButton: View {
    @Environment(AppModel.self) private var model
    let item: Item
    // The Mac adds an ellipsis: the action opens a page that asks for more.
    #if os(macOS)
    static let title = "Share via TouchSafe…"
    #else
    static let title = "Share via TouchSafe"
    #endif
    var body: some View {
        if model.canShare, !item.newer {
            BigButton(Self.title,symbol:"person.line.dotted.person",kind:.plain) { model.startShare(item.id) }
                .padding(.top,40)
        }
    }
}
