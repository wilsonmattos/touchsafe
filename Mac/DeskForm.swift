import AppKit
import SwiftUI
import UniformTypeIdentifiers

// Adding or changing something at a desk: the pictures on the left, the values on the right, and Tab from one to the next.
// What is typed lives in the model's CardForm, so nothing is lost by an error or a lock.
struct DeskForm: View {
    @Environment(AppModel.self) private var model
    @Environment(Desk.self) private var desk
    @Environment(\.dynamicTypeSize) private var size
    @Bindable var form: CardForm
    @FocusState private var spot: Spot?
    private static let top = "top"
    // As it is in the vault, and not as it is being typed, with what the form has seen of it
    private var saved: Item? { model.item(form.item.id).map { var item = $0; item.shown = form.item.shown; return item } }
    private var kind: Kind { form.item.kind }
    var body: some View {
        if form.cutting != nil { CutView(form:form) }
        else if form.picksKind { KindView(form:form) }
        else {
            whole
                .accessibilityHidden(form.checking != nil || form.waitsToSave)
                .overlay { if form.checking != nil { CheckView(form:form) { here in form.checking = nil; show(here) } } }
                .overlay { if form.waitsToSave { StillReading(form:form) } }
        }
    }
    private var whole: some View {
        VStack(spacing:0) {
            HStack(spacing:16) {
                Text(form.isNew ? kind.adding : "Edit \(kind.long)").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader).frame(maxWidth:.infinity,alignment:.leading)
                Picture(form.front,longest:form.unveils ? Previews.row : Previews.veiled) { Likeness(form.item).lying() }.veiled(!form.unveils).frame(width:76,height:50)       // the drawing takes on the name while it is typed
            }
            .padding(.horizontal,26).padding(.top,22).padding(.bottom,10)
            ScrollViewReader { page in
                ScrollView {
                    VStack(alignment:.leading,spacing:0) {
                        if let problem = form.problem { ProblemLabel(problem).padding(.bottom,4).id(Self.top) }
                        ReadingState(form:form)
                        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment:.leading,spacing:0)) : AnyLayout(HStackLayout(alignment:.top,spacing:24))
                        layout {
                            // A note is its text.
                            if kind == .note { fields.frame(maxWidth:.infinity) }
                            pictures.frame(maxWidth:size.isAccessibilitySize ? .infinity : 300)
                            if kind != .note { fields.frame(maxWidth:.infinity) }
                        }
                        if !form.isNew, let item = saved { DeleteButton(item:item,unsaved:form.hasWork).frame(maxWidth:300).disabled(form.busy) }
                    }
                    .padding(.horizontal,26).padding(.bottom,20)
                }
                .onChange(of:form.problem) { _,problem in
                    guard let problem = problem else { return }
                    AccessibilityNotification.Announcement(problem).post()
                    withAnimation { page.scrollTo(Self.top,anchor:.top) }
                }
            }
            .disabled(form.saving)
            Hairline()
            HStack(spacing:12) {
                Spacer()
                BigButton("Cancel",kind:.plain) { desk.closeForm() }.frame(width:170*TextSize.now.by).disabled(form.saving)
                BigButton("Save",symbol:"checkmark",busy:form.busy) { Task { await model.save(form) } }.frame(width:170*TextSize.now.by)
            }
            .padding(.horizontal,26).padding(.vertical,14)
        }
        .foregroundStyle(Theme.ink)
        .background(Theme.paper)
        .overlay { if desk.target == .form { DropFrame("Add it to this \(kind.long.lowercased())") } }
        // A number is in view while somebody types it, and covered as soon as they go on.
        .onChange(of:spot) { old,now in
            form.typing = now
            if old == .field(.number), kind == .card { form[.number] = CardWords.grouped(form[.number]) }
            if case .field(let field) = now, field.isSecret { form.open = field } else { form.open = nil }
        }
        .onChange(of:model.showsCover) { spot = nil }
        .onChange(of:form.checking) { if form.checking != nil { spot = nil } }
        .onAppear { if form.isNew { spot = form.spots.first }; desk.goOn(form) }
    }

    // Pictures
    private var pictures: some View {
        VStack(alignment:.leading,spacing:0) {
            Text("Pictures & files").sectionTitle()
            VStack(spacing:0) {
                ForEach($form.shots) { $shot in if shot.isPicture { DeskShot(form:form,shot:$shot) } else { DeskFile(form:form,shot:$shot) }; Hairline().padding(.leading,14) }
                VStack(alignment:.leading,spacing:10) {
                    if form.reading { HStack(spacing:10) { ProgressView().controlSize(.small); Text("Reading the picture") }.font(.body) }
                    Text("Drop a picture or any file up to 50 MB here, or:").font(.body).foregroundStyle(Theme.soft).fixedSize(horizontal:false,vertical:true)
                    BigButton("Choose a File",symbol:"folder",kind:.plain) { desk.chooseFile() }
                    BigButton("Paste",symbol:"doc.on.clipboard",kind:.plain) { desk.pastePicture() }
                    BigButton("Use iPhone Camera",symbol:"iphone",kind:.plain) { desk.chooseCamera() }
                }
                .padding(14).disabled(form.busy)
            }
            .slab()
        }
    }

    // Fields
    private var fields: some View {
        VStack(alignment:.leading,spacing:0) {
            Text(kind == .note ? "Notes" : "Details").sectionTitle()
            VStack(spacing:0) {
                ForEach(form.spots,id:\.self) { here in
                    if here != form.spots.first { Hairline().padding(.leading,16) }
                    row(here)
                }
                if !form.showsSecondCode, form.item.kind == .card {
                    Hairline().padding(.leading,16)
                    Button { form.wantsSecondCode = true; show(.field(.code2)) } label: {
                        Label("Add a Second Code",systemImage:"plus").font(.body.weight(.semibold)).foregroundStyle(Theme.accent)
                            .frame(maxWidth:.infinity,minHeight:Metrics.button,alignment:.leading).padding(.horizontal,16)
                    }
                    .buttonStyle(RowStyle())
                }
            }
            .slab()
            if let doubt = form.numberDoubt { ProblemLabel(doubt).padding(.top,10) }
        }
    }
    // A PIN or a Social Security number only after Touch ID, also here.
    private func show(_ here: Spot) {
        if case .field(let field) = here, field.isProtected, form.hides(field) { Task { if await model.confirm(Ask.show(field)) { open(here) } }; return }
        open(here)
    }
    private func open(_ here: Spot) {
        if case .field(let field) = here, field.isSecret { form.open = field }
        DispatchQueue.main.async { spot = here }        // the field has to be there first
    }
    private func text(_ here: Spot) -> Binding<String> {
        switch here {
        case .title: return $form.item.title
        case .field(let field): return Binding(get:{ form.hides(field) ? "" : form[field] },set:{ typed in
            guard !form.hides(field) else { return }
            form[field] = [.expires,.born,.issued].contains(field) ? (kind == .card ? CardWords.expiration(typed) : CardWords.date(typed)) : typed
        })
        }
    }
    private static let mono: Set<Field> = FormWords.mono.union([.number,.code,.code2,.pin,.ssn,.expires,.born,.issued])
    @ViewBuilder private func row(_ here: Spot) -> some View {
        let field: Field? = if case .field(let field) = here { field } else { nil }
        let hidden = field.map(form.hides) ?? false, lines = field.map { FormWords.lines($0) > 1 } ?? false
        HStack(spacing:10) {
            VStack(alignment:.leading,spacing:3) {
                HStack(spacing:8) {
                    Text(form.title(here)).font(.subheadline).foregroundStyle(spot == here ? Theme.accent : Theme.soft).accessibilityHidden(true)
                    if form.unchecked.contains(here) { CheckMark() }
                }
                ZStack(alignment:.leading) {
                    // The field stays where it is while it is covered, and is empty and out of reach.
                    TextField(form.title(here),text:text(here),prompt:Text(Self.example(here,form)).foregroundStyle(Theme.soft.opacity(0.85)),axis:lines ? .vertical : .horizontal)
                        .textFieldStyle(.plain).lineLimit(lines ? 1...8 : 1...1)
                        .font(field.map(Self.mono.contains) == true ? .system(.title3,design:.monospaced) : .title3)
                        .autocorrectionDisabled()
                        .focused($spot,equals:here)
                        .onSubmit { next(here) }
                        .accessibilityLabel(form.title(here)+(form.unchecked.contains(here) ? ", check this" : ""))
                        .opacity(hidden ? 0 : 1).disabled(hidden).accessibilityHidden(hidden)
                    if hidden, let field = field {
                        let covered = CoveredShape.value(form.item,field)
                        CoveredNumber(groups:covered.groups,count:covered.count,ending:covered.ending,size:16*TextSize.now.by)
                    }
                }
                .frame(minHeight:24*TextSize.now.by)
            }
            .frame(maxWidth:.infinity,alignment:.leading)
            if hidden {
                Button { show(here) } label: {
                    Text("Show").font(.body.weight(.semibold)).foregroundStyle(Theme.accent).padding(.horizontal,14).frame(minHeight:Metrics.target).background(Theme.quiet,in:Capsule()).contentShape(Capsule())
                }
                .buttonStyle(.plain).accessibilityLabel("Show \(form.title(here))")
            }
        }
        .padding(.horizontal,16).padding(.vertical,9).frame(minHeight:Metrics.row)
        .contentShape(Rectangle())
        .onTapGesture { show(here) }
    }
    private static func example(_ here: Spot,_ form: CardForm) -> String {
        guard form.item.kind == .card else {
            switch here {
            case .title: return FormWords.titleExample(form.item.kind)
            case .field(.number): return "As it is printed"
            case .field(let field): return [.expires,.born,.issued].contains(field) ? "MM/DD/YYYY" : Field.examples[field] ?? ""
            }
        }
        switch here {
        case .title: return "Such as Harbor Bank"
        case .field(.number): return "On the card"
        case .field(.expires): return "MM/YY"
        case .field(.name): return "Alex Morgan"
        case .field(.code): return form.isAmex ? "Above the number" : "Usually on the back"
        case .field(.code2): return form.isAmex ? "Beside the signature" : "If the card has one"
        case .field(.phone): return "On the back"
        case .field(.pin): return "If the card has one"
        case .field(.billing): return "Street, city"
        case .field(.notes): return "Anything else"
        default: return ""
        }
    }
    // Return goes on like Tab, past what is covered.
    private func next(_ here: Spot) {
        guard let i = form.spots.firstIndex(of:here) else { return }
        spot = form.spots.dropFirst(i+1).first { if case .field(let field) = $0 { return !form.hides(field) } else { return true } }
    }
}

// A picture in the form: which side it is, and what can be done with it.
private struct DeskShot: View {
    @Environment(AppModel.self) private var model
    let form: CardForm
    @Binding var shot: CardForm.Shot
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack(spacing:12) {
                Picture(shot,longest:form.unveils ? Previews.row : Previews.veiled) { Likeness(form.item,shot.side == .back ? .back : .front).lying(0.5) }.veiled(!form.unveils).frame(width:84,height:56).opacity(shot.removed ? 0.45 : 1)
                VStack(alignment:.leading,spacing:2) {
                    Text(form.item.kind.title(of:shot.side)).font(.body.weight(.semibold))
                    Text(shot.removed ? "Goes when you save" : shot.isSaved ? "Saved picture" : "New picture").font(.subheadline).foregroundStyle(Theme.soft)
                }
            }
            .accessibilityElement(children:.ignore).accessibilityLabel("\(form.item.kind.title(of:shot.side)) picture").accessibilityAddTraits(.isImage)
            // A passport has one page that counts, and a note has no sides.
            if !shot.removed, form.item.kind != .passport, form.item.kind != .note { SideChoice(side:$shot.side) }
            HStack(spacing:8) {
                if case .new(let clean) = shot.source {
                    // Cutting shows it whole, so a veiled one asks Touch ID first.
                    BigButton("Cut",symbol:"crop",kind:.plain) { Task { if !form.unveils { guard await model.confirm(Ask.show(.ssn)) else { return } }; await model.cut(clean.jpeg,into:form,replacing:shot) } }.accessibilityLabel("Turn or Cut")
                    BigButton("Remove",symbol:"xmark",kind:.plain) { form.shots.removeAll { $0.id == shot.id } }
                } else {
                    BigButton(shot.removed ? "Keep Picture" : "Remove Picture",symbol:shot.removed ? "arrow.uturn.backward" : "xmark",kind:.plain) { shot.removed.toggle() }
                }
            }
        }
        .padding(14)
    }
}

// A file in the form: its sign, its name and size, and whether it stays. It has no side and nothing to cut.
private struct DeskFile: View {
    let form: CardForm
    @Binding var shot: CardForm.Shot
    var body: some View {
        let file = shot.file, name = file?.name ?? "Made by a newer TouchSafe", kind = file?.kind ?? (words:"Update to open it",symbol:"questionmark.square.dashed")
        VStack(alignment:.leading,spacing:10) {
            HStack(spacing:12) {
                FileSign(symbol:kind.symbol,words:kind.words,small:true).frame(width:84,height:56).opacity(shot.removed ? 0.45 : 1)
                VStack(alignment:.leading,spacing:2) {
                    Text(name).font(.body.weight(.semibold)).lineLimit(2).truncationMode(.middle)
                    Text(shot.removed ? "Goes when you save" : [shot.isSaved ? "Saved file" : "New file",file?.sizeWords].compactMap { $0 }.joined(separator:", "))
                        .font(.subheadline).foregroundStyle(Theme.soft)
                }
            }
            .accessibilityElement(children:.ignore).accessibilityLabel("File \(name)").accessibilityValue([kind.words,file?.sizeWords].compactMap { $0 }.joined(separator:", "))
            if !shot.isNewer {
                if shot.isSaved {
                    BigButton(shot.removed ? "Keep File" : "Remove File",symbol:shot.removed ? "arrow.uturn.backward" : "xmark",kind:.plain) { shot.removed.toggle() }
                } else {
                    BigButton("Remove",symbol:"xmark",kind:.plain) { form.shots.removeAll { $0.id == shot.id } }.accessibilityLabel("Remove File")
                }
            }
        }
        .padding(14)
    }
}
