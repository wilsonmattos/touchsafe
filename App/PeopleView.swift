import SwiftUI

// Settings → People, on the iPhone, the iPad and the Mac: who the owner shares items with, the owner's own name, and the ways
// to add a person. Each step replaces the page's contents (PeopleDesk.Step); what they do is in Core/PeopleModel.swift.

// The group in Settings, after Backup. Only where sharing can work: this device's own keys, in its own Keychain.
struct PeopleRows: View {
    @Environment(AppModel.self) private var model
    let signs: CGFloat
    var body: some View {
        if model.canShare {
            Text("Sharing").sectionTitle()
            Button { model.openPeople() } label: {
                HStack(spacing:14) {
                    Image(systemName:"person.2").font(.title3.weight(.medium)).foregroundStyle(Theme.accent).frame(width:signs)
                    VStack(alignment:.leading,spacing:2) {
                        Text("People").font(.title3).foregroundStyle(Theme.ink)
                        Text(PeopleWords.row).font(.body).foregroundStyle(Theme.soft).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                    }
                    .frame(maxWidth:.infinity,alignment:.leading)
                    Image(systemName:"chevron.right").font(.body.weight(.semibold)).foregroundStyle(Theme.faint).accessibilityHidden(true)
                }
                .padding(.horizontal,16).padding(.vertical,10).frame(minHeight:Metrics.row)
            }
            .buttonStyle(RowStyle())
            .accessibilityLabel("People").accessibilityHint(PeopleWords.row)
            .slab()
        }
    }
}

// One page of sharing: a large title, what it says, and its buttons at the bottom.
struct SharePage<Content: View,Buttons: View>: View {
    let title: String, content: Content, buttons: Buttons
    init(_ title: String,@ViewBuilder content: () -> Content,@ViewBuilder buttons: () -> Buttons) { self.title = title; self.content = content(); self.buttons = buttons() }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                Text(title).font(.largeTitle.bold()).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader).fixedSize(horizontal:false,vertical:true)
                content
            }
            .frame(maxWidth:.infinity,alignment:.leading)
            .padding(.horizontal,Metrics.gap).padding(.top,24).padding(.bottom,32)
            .column()
        }
        .scrollDismissesKeyboard(.interactively)
        .paper()
        .safeAreaInset(edge:.bottom,spacing:0) { BottomBar { buttons } }
    }
}
extension Text {
    // What a page says under its title.
    func pageWords() -> some View { font(.title3).foregroundStyle(Theme.soft).fixedSize(horizontal:false,vertical:true) }
}

// A row that opens something, as in Settings.
struct PeopleRow: View {
    let title: String, detail: String?, symbol: String, action: () -> Void
    init(_ title: String,detail: String? = nil,symbol: String,action: @escaping () -> Void) { self.title = title; self.detail = detail; self.symbol = symbol; self.action = action }
    var body: some View {
        Button(action:action) {
            HStack(spacing:14) {
                Image(systemName:symbol).font(.title3.weight(.medium)).foregroundStyle(Theme.accent).frame(minWidth:30)
                VStack(alignment:.leading,spacing:2) {
                    Text(title).font(.title3).foregroundStyle(Theme.ink)
                    if let detail { Text(detail).font(.body).foregroundStyle(Theme.soft).multilineTextAlignment(.leading) }
                }
                .fixedSize(horizontal:false,vertical:true)
                .frame(maxWidth:.infinity,alignment:.leading)
                Image(systemName:"chevron.right").font(.body.weight(.semibold)).foregroundStyle(Theme.faint).accessibilityHidden(true)
            }
            .padding(.horizontal,16).padding(.vertical,10).frame(minHeight:Metrics.target+8)
        }
        .buttonStyle(RowStyle())
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(title).accessibilityValue(detail ?? "").accessibilityAddTraits(.isButton)
    }
}

// A name typed by the owner: their own, or their label of a person.
struct NameField: View {
    let label: String
    @Binding var typed: String
    var typing: FocusState<Bool>.Binding
    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            Text(label).font(.body.weight(.semibold)).foregroundStyle(Theme.soft)
            TextField("",text:$typed,prompt:Text("Name").foregroundStyle(Theme.soft))
                .textFieldStyle(.plain).font(.title3).foregroundStyle(Theme.ink)
                .autocorrectionDisabled().textInputAutocapitalization(.words).submitLabel(.done)
                .focused(typing)
                .onChange(of:typed) { if typed.count > ShareRules.longest { typed = String(typed.prefix(ShareRules.longest)) } }
                .padding(.horizontal,16).frame(minHeight:Metrics.button)
                .background(Theme.raised,in:RoundedRectangle(cornerRadius:Metrics.corner,style:.continuous))
                .overlay(RoundedRectangle(cornerRadius:Metrics.corner,style:.continuous).strokeBorder(Theme.hairline,lineWidth:1))
                .accessibilityLabel(label)
        }
    }
}

struct PeopleView: View {
    @Environment(AppModel.self) private var model
    @State private var typed = ""
    @State private var renaming = false
    @FocusState private var typing: Bool
    private var desk: PeopleDesk { model.people }
    private var free: Bool { desk.removing == nil && model.notice == nil }        // no question over the page: Escape belongs to it
    var body: some View {
        Group {
            switch desk.step {
            case .list: list
            case .name: name
            case .add: add
            case .showCode: showCode
            case .scan: scan
            case .sendCard: sendCard
            case .person(let id): person(id)
            }
        }
        .disabled(desk.working && desk.step != .scan)
        .overlay {
            if let person = desk.removing {
                Panel(title:"Remove \(person.name)?",text:PeopleWords.removeText) {
                    BigButton("Remove",kind:.plain) { Task { await model.removePerson(person) } }
                    BigButton("Keep") { model.keepPerson() }.padKey(.cancelAction)
                }
            }
        }
        .onChange(of:desk.step) { _,step in
            // A person just added opens with the name ready to change; every other step starts plain.
            if case .person(let id) = step, desk.renameFirst, let person = desk.book.people[id] {
                (typed,renaming,typing,desk.renameFirst) = (person.name,true,true,false)
            } else { (renaming,typing) = (false,false) }
        }
    }

    private var list: some View {
        SharePage("People") {
            Text(PeopleWords.note).pageWords()
            VStack(spacing:0) {
                PeopleRow("Your Name",detail:desk.book.me?.name ?? "Not chosen yet",symbol:"person.crop.circle") { model.go(.name) }
            }
            .slab()
            if desk.book.list.isEmpty {
                Text(PeopleWords.nobody).font(.title3).foregroundStyle(Theme.soft).fixedSize(horizontal:false,vertical:true)
            } else {
                VStack(spacing:0) {
                    ForEach(desk.book.list) { person in
                        if person.id != desk.book.list.first?.id { Hairline().padding(.leading,60) }
                        PeopleRow(person.name,symbol:"person") { model.go(.person(person.id)) }
                    }
                }
                .slab()
            }
            problem
        } buttons: {
            BigButton("Add Person",symbol:"person.badge.plus",kind:.plain) { model.go(.add) }
            BigButton("Done") { model.closePeople() }.padKey(.cancelAction,when:free)
        }
    }

    private var name: some View {
        SharePage("Your Name") {
            Text(PeopleWords.nameNote).pageWords()
            NameField(label:"Your name",typed:$typed,typing:$typing)
            problem
        } buttons: {
            BigButton("Cancel",kind:.plain) { model.go(.list) }.padKey(.cancelAction,when:free)
            BigButton("Save",symbol:"checkmark",busy:desk.working) { Task { await model.saveMyName(typed) } }.disabled(ShareRules.tidy(typed) == nil)
        }
        .onAppear { (typed,typing) = (desk.book.me?.name ?? "",true) }
    }

    private var add: some View {
        SharePage("Add Person") {
            Text(PeopleWords.addNote).pageWords()
            Text("Together").sectionTitle()
            VStack(spacing:0) {
                PeopleRow("Show My Code",detail:"They scan it with TouchSafe",symbol:"qrcode") { model.go(.showCode) }
                if PeopleCamera.exists {
                    Hairline().padding(.leading,60)
                    PeopleRow("Scan Their Code",detail:"You scan the code on their screen",symbol:"camera") { model.go(.scan) }
                }
            }
            .slab()
            Text("Apart").sectionTitle()
            VStack(spacing:0) {
                PeopleRow("Send My Card",detail:"Then read the 6 words on a call",symbol:"paperplane") { model.go(.sendCard) }
            }
            .slab()
        } buttons: {
            BigButton("Back",kind:.plain) { model.go(.list) }.padKey(.cancelAction,when:free)
        }
    }

    private var showCode: some View {
        SharePage("My Code") {
            Text(PeopleWords.showNote).pageWords()
            if let card = desk.card {
                CardCode(card:card)
                Text(card.name).font(.title2.bold()).foregroundStyle(Theme.ink).frame(maxWidth:.infinity)
            } else if desk.problem == nil { working("Making your card") }
            problem
        } buttons: {
            BigButton("Done") { model.go(.list) }.padKey(.cancelAction,when:free)
        }
    }

    private var scan: some View {
        SharePage("Scan Their Code") {
            Text(PeopleWords.scanNote).pageWords()
            PeopleCamera()
            if desk.working { working("Adding") }
            if desk.problem != nil {
                problem
                BigButton("Scan Again",symbol:"camera",kind:.plain) { model.go(.add); Task { model.go(.scan) } }        // a camera of its own, which tries every code again
            }
        } buttons: {
            BigButton("Back",kind:.plain) { model.go(.add) }.padKey(.cancelAction,when:free)
        }
    }

    private var sendCard: some View {
        SharePage("Send My Card") {
            Text(PeopleWords.sendNote).pageWords()
            Text("Your 6 words").sectionTitle()
            WordsCard(words:desk.cardWords)
            if let file = desk.cardFile { ShareOut(file:file) { end,_ in model.cardReported(file,end) } }
            CardSaved()
            problem
        } buttons: {
            BigButton("Send Again",symbol:"square.and.arrow.up",kind:.plain) { model.go(.sendCard) }.disabled(desk.card == nil || desk.cardFile != nil)
            BigButton("Done") { model.go(.list) }.padKey(.cancelAction,when:free)
        }
    }

    @ViewBuilder private func person(_ id: UUID) -> some View {
        if let person = desk.book.people[id], !person.removed {
            SharePage(renaming ? "Rename" : person.name) {
                Text(renaming ? PeopleWords.labelNote : PeopleWords.personNote).pageWords()
                if renaming { NameField(label:"Name of this person",typed:$typed,typing:$typing) }
                if let calls = PeopleWords.callsThemselves(person) { Text(calls).font(.body).foregroundStyle(Theme.soft) }
                problem
                if !renaming {
                    BigButton("Remove \(person.name)",symbol:"person.badge.minus",kind:.plain) { model.askRemovePerson(person) }.padding(.top,24)
                }
            } buttons: {
                if renaming {
                    BigButton("Cancel",kind:.plain) { (renaming,typing,desk.problem) = (false,false,nil) }.padKey(.cancelAction,when:free)
                    BigButton("Save",symbol:"checkmark",busy:desk.working) {
                        Task { if await model.renamePerson(id,typed) { (renaming,typing) = (false,false) } }
                    }.disabled(ShareRules.tidy(typed) == nil)
                } else {
                    BigButton("Rename",symbol:"pencil",kind:.plain) { (typed,renaming,typing) = (person.name,true,true) }
                    BigButton("Done") { model.go(.list) }.padKey(.cancelAction,when:free)
                }
            }
        } else {
            list
        }
    }

    @ViewBuilder private var problem: some View {
        if let words = desk.problem { ProblemLabel(words).accessibilityIdentifier("problem") }
    }
    private func working(_ words: String) -> some View {
        HStack(spacing:12) { ProgressView(); Text(words).font(.title3).foregroundStyle(Theme.soft) }.accessibilityElement(children:.combine)
    }
}
