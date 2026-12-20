import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// Adding or changing a card, a document or a note. What is typed lives in the model's CardForm, so
// nothing is lost by an error or a lock.
struct FormView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    @Bindable var form: CardForm
    @FocusState private var spot: Spot?
    @State private var leaving = false
    @State private var choosing = false
    @State private var chosen: PhotosPickerItem?
    @State private var picked: CardForm.Shot.ID?      // the picture whose choices are open
    private static let bottom = "bottom", photos = "photos"
    // As it is in the vault, and not as it is being typed, with what the form has seen of it
    private var saved: Item? { model.item(form.item.id).map { var item = $0; item.shown = form.item.shown; return item } }
    var body: some View {
        if form.picksKind { KindView(form:form).presentationBackground(Theme.paper) } else { whole }
    }
    private var kind: Kind { form.item.kind }
    private var whole: some View {
        ScrollViewReader { page in
            ScrollView {
                VStack(alignment:.leading,spacing:0) {
                    HStack(spacing:16) {
                        Text(form.isNew ? kind.adding : "Edit \(kind.long)").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader).frame(maxWidth:.infinity,alignment:.leading)
                        // The drawing takes on the name and the kind while they are typed.
                        if !size.isAccessibilitySize { Picture(form.front,longest:form.unveils ? Previews.row : Previews.veiled) { Likeness(form.item).lying() }.veiled(!form.unveils).frame(width:92,height:62) }
                    }
                    .padding(.top,24)
                    ReadingState(form:form)
                    // A new card starts with its pictures. In a saved one, somebody looks for a field.
                    // A note is its text.
                    if form.isNew && kind != .note { pictures; fields } else { fields; pictures }
                    if let problem = form.problem, form.cutting == nil { ProblemLabel(problem).padding(.top,Metrics.gap).id(Self.bottom) }
                    if !form.isNew, let item = saved { DeleteButton(item:item,unsaved:form.hasWork).disabled(form.busy).padding(.bottom,48) }      // away from Cancel and Save
                }
                .foregroundStyle(Theme.ink)
                .padding(.horizontal,Metrics.gap).padding(.bottom,Metrics.gap)
                .column()
            }
            .scrollDismissesKeyboard(.interactively)
            .disabled(form.saving)
            #if DEBUG
            .task {
                guard [.shots,.choices,.fileChoices].contains(Demo.screen) else { return }
                try? await Task.sleep(for:.seconds(1)); page.scrollTo(Self.photos,anchor:.bottom)
                if Demo.screen == .choices { picked = form.shots.first?.id }
                if Demo.screen == .fileChoices { picked = form.shots.first { !$0.isPicture }?.id }
            }
            #endif
            .onChange(of:form.problem) { _,problem in
                guard let problem = problem else { return }
                AccessibilityNotification.Announcement(problem).post()
                withAnimation { page.scrollTo(Self.bottom,anchor:.bottom) }
            }
        }
        .paper()
        .onDrop(of:[.item],isTargeted:nil,perform:dropped)
        .safeAreaInset(edge:.bottom,spacing:0) { bar }
        .accessibilityHidden(form.checking != nil)
        .overlay { if form.checking != nil { CheckView(form:form) { spot in form.checking = nil; go(spot) } } }
        .overlay { if form.waitsToSave { StillReading(form:form) } }
        .overlay { if let id = picked, form.checking == nil, !form.waitsToSave { ShotChoices(form:form,id:id) { picked = nil } } }
        .onChange(of:form.shots) { if let id = picked, !form.shots.contains(where:{ $0.id == id }) { picked = nil } }
        // A number is in view while somebody types it, and covered as soon as they go on.
        .onChange(of:form.checking) { if form.checking != nil { spot = nil } }
        .onChange(of:spot) { old,now in
            form.typing = now
            if old == .field(.number), kind == .card { form[.number] = CardWords.grouped(form[.number]) }
            guard case .field(let field) = now, field.isSecret else { form.open = nil; return }
            // Only Show brings a covered one into view, and not the Tab key.
            if form.hides(field) { form.open = nil; spot = nil } else { form.open = field }
        }
        // Nobody types behind the cover, and after it somebody has to choose a field again.
        .onChange(of:model.showsCover) { spot = nil }
        .messages(when:form.cutting == nil && form.scan == nil && !model.showsCover)
        .trashQuestions(when:form.cutting == nil && form.scan == nil && !model.showsCover)
        .interactiveDismissDisabled(form.hasWork || form.busy)      // a slip of the hand must not cost the typing
        .presentationBackground(Theme.paper)
        .question(form.isNew ? "Discard this \(kind.thing)?" : "Discard your changes?","Nothing has been saved yet.",shown:$leaving,stay:"Keep Editing",go:"Discard") { model.form = nil }
        .fullScreenCover(isPresented:Binding(get:{ form.cutting != nil && form.scan == nil },set:{ if !$0 { form.cutting = nil } })) { CutView(form:form).tint(Theme.accent) }
        .fullScreenCover(item:Binding(get:{ form.scan },set:{ if $0 == nil { model.endScan(form) } })) { ScanView(form:form,scan:$0).tint(Theme.accent) }
        .fileImporter(isPresented:$choosing,allowedContentTypes:[.item]) { answer in
            guard case .success(let file) = answer else { return }
            arrive { try Incoming.any(file) }
        }
        // As data only: asked for a file, the picker would put one into the app's folder.
        .onChange(of:chosen) { _,item in
            guard let item = item else { return }
            chosen = nil
            load { try await Incoming.library(item) }
        }
    }
    private func load(_ read: @escaping @Sendable () async throws -> Data) {
        Task {
            do { await model.cut(try await read(),into:form) } catch { form.problem = error.localizedDescription }
        }
    }
    // A picture or a file, from Files, the clipboard or a drop.
    private func arrive(_ read: @escaping @Sendable () async throws -> Arriving) {
        Task {
            do { await model.arrive(try await read(),into:form) } catch { form.problem = error.localizedDescription }
        }
    }
    // Dropped onto the form, on the iPad from another app. One at a time, each as it would come from Files.
    private func dropped(_ given: [NSItemProvider]) -> Bool {
        guard !form.busy, !given.isEmpty else { return false }
        Task {
            for one in given where model.form === form {
                do { await model.arrive(try await Incoming.provided([one]),into:form) } catch { form.problem = error.localizedDescription }
                while (form.cutting != nil || form.reading) && model.form === form { try? await Task.sleep(for:.milliseconds(200)) }       // a picture is cut first
            }
        }
        return true
    }

    // While somebody types, the same two places go on to the next field or put the keyboard away.
    private var bar: some View {
        BottomBar {
            if let now = spot {
                BigButton("Done",symbol:"keyboard.chevron.compact.down",kind:.plain) { spot = nil }
                if let next = after(now) { BigButton("Next",symbol:"arrow.down") { go(next) } }
            } else {
                BigButton("Cancel",kind:.plain) { if form.hasWork { leaving = true } else { model.form = nil } }.disabled(form.saving)
                BigButton("Save",symbol:"checkmark",busy:form.busy) { Task { await model.save(form) } }
            }
        }
    }
    private var order: [Spot] { form.spots }
    // Next goes past what is covered: only Show brings that into view.
    private func after(_ now: Spot) -> Spot? {
        guard let i = order.firstIndex(of:now) else { return nil }
        return order.dropFirst(i+1).first { if case .field(let field) = $0 { return !form.hides(field) } else { return true } }
    }
    private func go(_ next: Spot) {
        if case .field(let field) = next, field.isSecret { form.open = field }
        spot = next
    }

    // Pictures
    private var pictures: some View {
        VStack(alignment:.leading,spacing:0) {
            Text("Pictures & files").sectionTitle()
            FormPictures(form:form,picked:$picked,chosen:$chosen,file:{ spot = nil; choosing = true },paste:{ copied in arrive { try await Incoming.provided(copied) } }) { spot = nil }
        }
        .id(Self.photos)
    }

    // Fields
    private var fields: some View {
        VStack(alignment:.leading,spacing:0) {
            Text(kind == .note ? "Notes" : "Details").sectionTitle()
            if kind == .card { cardFields } else {
                VStack(spacing:0) { ForEach(form.spots,id:\.self) { document($0,last:$0 == form.spots.last) } }.slab()
            }
            if let doubt = form.numberDoubt { ProblemLabel(doubt).padding(.top,10) }
        }
    }
    @ViewBuilder private func document(_ here: Spot,last: Bool) -> some View {
        switch here {
        case .title: row(form.title(.title),.title,$form.item.title,FormWords.titleExample(kind),last:last) { $0.textInputAutocapitalization(.words) }
        case .field(.number): secret(.number,"As it is printed",last:last) { $0.keyboardType(kind == .bank ? .asciiCapableNumberPad : .asciiCapable).textInputAutocapitalization(.characters) }
        case .field(.pin): secret(.pin,Field.examples[.pin] ?? "",last:last) { $0.keyboardType(.asciiCapableNumberPad) }
        case .field(.ssn): secret(.ssn,Field.examples[.ssn] ?? "",last:last) { $0.keyboardType(.asciiCapableNumberPad) }
        case .field(let field) where [.expires,.born,.issued].contains(field):
            row(form.title(field),here,$form[field],kind == .membership ? "MM/YY or MM/DD/YYYY" : "MM/DD/YYYY",mono:true,last:last) { $0.keyboardType(.asciiCapableNumberPad) }
                .onChange(of:form[field]) { _,now in let tidy = CardWords.date(now); if tidy != now { form[field] = tidy } }
        case .field(let field):
            row(form.title(field),here,$form[field],Field.examples[field] ?? "",mono:FormWords.mono.contains(field),lines:FormWords.lines(field),last:last) {
                $0.keyboardType(FormWords.keyboard(field)).textInputAutocapitalization(FormWords.capitals(field))
            }
        }
    }
    private var cardFields: some View {
            VStack(spacing:0) {
                row("Card",.title,$form.item.title,"Such as Harbor Bank") { $0.textInputAutocapitalization(.words) }
                secret(.number,"On the card") { $0.keyboardType(.asciiCapableNumberPad).textContentType(.creditCardNumber) }
                row(form.title(.expires),.field(.expires),$form[.expires],"MM/YY",mono:true) { $0.keyboardType(.asciiCapableNumberPad) }
                    .onChange(of:form[.expires]) { _,now in
                        let tidy = CardWords.expiration(now)
                        if tidy != now { form[.expires] = tidy }
                    }
                secret(.code,form.isAmex ? "Above the number" : "Usually on the back") { $0.keyboardType(.asciiCapableNumberPad).textContentType(.creditCardSecurityCode) }
                if form.showsSecondCode {
                    secret(.code2,form.isAmex ? "Beside the signature" : "If the card has one") { $0.keyboardType(.asciiCapableNumberPad) }
                } else {
                    Button { form.wantsSecondCode = true; go(.field(.code2)) } label: {
                        Label("Add a Second Code",systemImage:"plus").font(.title3.weight(.semibold)).foregroundStyle(Theme.accent)
                            .frame(maxWidth:.infinity,minHeight:Metrics.button,alignment:.leading).padding(.horizontal,16)
                    }
                    .buttonStyle(RowStyle())
                    Hairline().padding(.leading,16)
                }
                secret(.pin,"If the card has one") { $0.keyboardType(.asciiCapableNumberPad) }
                row(form.title(.name),.field(.name),$form[.name],"Alex Morgan") { $0.textInputAutocapitalization(.words).textContentType(.name) }
                row(form.title(.phone),.field(.phone),$form[.phone],"On the back",mono:true) { $0.keyboardType(.phonePad) }
                row(form.title(.billing),.field(.billing),$form[.billing],"Street, city",lines:3) { $0.textInputAutocapitalization(.words).textContentType(.fullStreetAddress) }
                row(form.title(.notes),.field(.notes),$form[.notes],"Anything else",lines:6,last:true) { $0.textInputAutocapitalization(.sentences) }
            }
            .slab()
    }
    // Covered as on the page, until Show. Whoever wants to change it has to see it. The field itself
    // stays where it is and is empty meanwhile: one that a lock takes away keeps the keyboard's
    // attention for good, and then no other field gets it.
    private func secret(_ field: Field,_ example: String,last: Bool = false,_ style: @escaping (AnyView) -> some View) -> some View {
        let hidden = form.hides(field)
        let text = Binding(get:{ form.hides(field) ? "" : form[field] },set:{ if !form.hides(field) { form[field] = $0 } })
        return ZStack {
            row(form.title(field),.field(field),text,example,mono:true,last:last,style).opacity(hidden ? 0 : 1).allowsHitTesting(!hidden).accessibilityHidden(hidden)
            if hidden { cover(field,last:last) }
        }
    }
    private func cover(_ field: Field,last: Bool) -> some View {
        VStack(spacing:0) {
            // A PIN or a Social Security number only after Face ID or Touch ID, also here.
            Button { if field.isProtected { Task { if await model.confirm(Ask.show(field)) { go(.field(field)) } } } else { go(.field(field)) } } label: {
                // In the largest letters both do not fit beside each other.
                let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment:.leading,spacing:8)) : AnyLayout(HStackLayout(spacing:12))
                layout {
                    VStack(alignment:.leading,spacing:4) {
                        named(form.title(field),.field(field),Theme.soft)
                        let covered = CoveredShape.value(form.item,field)
                        CoveredNumber(groups:covered.groups,count:covered.count,ending:covered.ending,size:20).frame(minHeight:28)
                    }
                    .frame(maxWidth:.infinity,alignment:.leading)
                    Text("Show").font(.title3.weight(.semibold)).foregroundStyle(Theme.accent)
                }
                .padding(.horizontal,16).padding(.vertical,10).frame(minHeight:Self.height)
            }
            .buttonStyle(RowStyle())
            .accessibilityElement(children:.ignore).accessibilityLabel("\(form.title(field)), covered\(form.unchecked.contains(.field(field)) ? ", check this" : "")").accessibilityHint("Shows it, to change it").accessibilityAddTraits(.isButton)
            if !last { Hairline().padding(.leading,16) }
        }
    }
    private static let height: CGFloat = 76
    // The name of a field, and the mark while its value was only read.
    private func named(_ title: String,_ here: Spot,_ color: Color) -> some View {
        let marked = form.unchecked.contains(here)
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment:.leading,spacing:4)) : AnyLayout(HStackLayout(spacing:8))
        return layout {
            Text(title).font(.subheadline).foregroundStyle(color)
            if marked { CheckMark() }
        }
    }
    // The name stays above the text, and the whole row takes the touch.
    private func row(_ title: String,_ here: Spot,_ text: Binding<String>,_ example: String,mono: Bool = false,lines: Int = 1,last: Bool = false,
                     _ style: (AnyView) -> some View) -> some View {
        let field = TextField(title,text:text,prompt:Text(example).font(.title3).foregroundStyle(Theme.soft.opacity(0.9)),axis:lines > 1 ? .vertical : .horizontal)
            .lineLimit(1...lines)
            .font(mono ? .system(.title3,design:.monospaced) : .title3)
            .minimumScaleFactor(0.5)
            .accessibilityLabel(form.unchecked.contains(here) ? "\(title), check this" : title)      // the example would be read instead
            .autocorrectionDisabled()       // and so the keyboard does not learn it
            .focused($spot,equals:here)
            .submitLabel(after(here) == nil ? .done : .next)
            .onSubmit { if let next = after(here) { go(next) } else { spot = nil } }
        return VStack(spacing:0) {
            VStack(alignment:.leading,spacing:4) {
                named(title,here,spot == here ? Theme.accent : Theme.soft).accessibilityHidden(true)
                style(AnyView(field)).frame(minHeight:28)
            }
            .padding(.horizontal,16).padding(.vertical,10)
            .frame(maxWidth:.infinity,minHeight:Self.height,alignment:.leading)
            .contentShape(Rectangle())
            .onTapGesture { go(here) }
            if !last { Hairline().padding(.leading,16) }
        }
    }
}

// How each field is typed on the iPhone and the iPad.
extension FormWords {
    static func keyboard(_ field: Field) -> UIKeyboardType {
        switch field {
        case .phone: return .phonePad
        case .routing, .wireRouting, .year, .pin, .ssn: return .asciiCapableNumberPad
        case .rxBIN, .rxPCN, .group, .swift, .iban, .vin, .plate: return .asciiCapable
        default: return .default
        }
    }
    static func capitals(_ field: Field) -> TextInputAutocapitalization {
        switch field {
        case .text, .notes: return .sentences
        case .licenseClass, .rxPCN, .group, .swift, .iban, .vin, .plate: return .characters
        default: return .words
        }
    }
}
