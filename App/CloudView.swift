import SwiftUI

// iCloud: connecting, the Recovery Key, the devices and the daily copies. What it does is in Core/CloudModel.swift.

// The group in Settings
struct CloudSettings: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let status = model.desk.status
        if model.hasCloud {
            Text("iCloud").sectionTitle()
            VStack(alignment:.leading,spacing:0) {
                if !status.on {
                    Text(offText(status)).font(.body).foregroundStyle(status.gone || status.unfinished ? Theme.ink : Theme.soft).fixedSize(horizontal:false,vertical:true).padding(16)
                    if status.unfinished { BigButton("Delete the Rest",kind:.plain) { model.openErase() }.padding([.horizontal,.bottom],16) }
                    BigButton("Use iCloud",symbol:"icloud") { model.desk.page = .connect }.padding([.horizontal,.bottom],16)
                } else {
                    VStack(alignment:.leading,spacing:4) {
                        Text(state(status)).font(.title3.weight(.semibold)).foregroundStyle(Theme.ink)
                        if let problem = status.problem { Text(problem).font(.body).foregroundStyle(Theme.ink) }
                        Text(received(status)).font(.body).foregroundStyle(Theme.soft)
                    }
                    .fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading).padding(16)
                    .accessibilityElement(children:.combine)
                    if status.otherAccount { line("Another Apple Account","Choose what to do") { model.desk.page = .connect } }
                    if status.leftBehind { line("TouchSafe Was Started Over","Type the new key, or begin again") { model.desk.page = .connect } }
                    else if status.foreign { line("iCloud Has Another Recovery Key","Type it, or begin again") { model.desk.page = .connect } }
                    else if status.keyChanged { line("Type the New Recovery Key","It was changed on another device") { model.desk.page = .connect } }
                    else if status.older != nil { line("Connect Your Other Device","It has another Recovery Key") { model.desk.page = .connect } }
                    line("Recovery Key",status.passwordSaved ? nil : "Not saved yet") { model.desk.page = .password }
                    line("Devices",nil) { model.openDevices() }
                    line("Daily Backups",nil) { model.openCopies() }
                    line("Turn Off iCloud",nil) { model.desk.question = .off }
                }
            }
            .slab()
        }
    }
    private func offText(_ status: CloudStatus) -> String {
        if status.unfinished { return "Deleting the iCloud copy did not finish, and part of it is still in iCloud. Nothing on this \(Device.name) was changed." }
        if status.gone { return "The iCloud copy was deleted, on another device or in your iCloud settings, so iCloud was turned off here. Your items here are kept. Use iCloud to begin a new iCloud copy." }
        return "Your items are only on this \(Device.name). With iCloud they are on all your devices, encrypted, and safe when this one is lost."
    }
    private func state(_ status: CloudStatus) -> String { status.otherAccount || status.leftBehind || status.foreign ? "iCloud is waiting for you" : status.unsent ? "Not sent to iCloud yet" : status.problem == nil ? "iCloud is on" : "iCloud needs a moment" }
    private func received(_ status: CloudStatus) -> String {
        guard let date = status.received else { return "Nothing has arrived from another device yet." }
        return "This \(Device.name) last received a change from another device: \(date.formatted(date:.abbreviated,time:.shortened))"
    }
    @ViewBuilder private func line(_ title: String,_ detail: String?,_ action: @escaping () -> Void) -> some View {
        Hairline().padding(.leading,16)
        CloudLine(title:title,detail:detail,action:action)
    }
}

struct CloudLine: View {
    let title: String, detail: String?, action: () -> Void
    static func spoken(_ title: String,_ detail: String?) -> String { [title,detail].compactMap { $0 }.joined(separator:", ") }
    var body: some View {
        Button(action:action) {
            HStack(spacing:12) {
                VStack(alignment:.leading,spacing:2) {
                    Text(title).font(.title3).foregroundStyle(Theme.ink)
                    if let detail { Text(detail).font(.body).foregroundStyle(Theme.soft) }
                }
                .multilineTextAlignment(.leading).frame(maxWidth:.infinity,alignment:.leading)
                Image(systemName:"chevron.right").font(.body.weight(.semibold)).foregroundStyle(Theme.faint).accessibilityHidden(true)
            }
            .padding(.horizontal,16).padding(.vertical,10).frame(minHeight:Metrics.button).fixedSize(horizontal:false,vertical:true)      // never cut off with "…"
        }
        .buttonStyle(RowStyle())
        .accessibilityLabel(Self.spoken(title,detail))
    }
}

// Below the list, only when something needs the person: a change that does not get out, or a question.
struct CloudNote: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let status = model.desk.status
        if status.on, status.otherAccount || status.problem != nil {
            let words = Self.words(status)
            // Beside the list of the Mac there is not always room for all of it, and half a sentence says nothing.
            ViewThatFits(in:.vertical) {
                line(words.title,words.detail,status)
                line(words.title,words.short,status).accessibilityLabel(CloudLine.spoken(words.title,words.detail))
            }
            .slab().padding(.top,20)
        } else if !status.on, status.gone || status.unfinished {
            VStack(spacing:0) {
                CloudLine(title:status.unfinished ? "iCloud Copy Partly Deleted" : "iCloud Copy Deleted",detail:status.unfinished ? "Part of it is still in iCloud" : "Your items here are kept") { model.settings = true }
            }
            .slab().padding(.top,20)
        }
    }
    private func line(_ title: String,_ detail: String?,_ status: CloudStatus) -> some View {
        CloudLine(title:title,detail:detail) { if status.otherAccount || status.older != nil { model.desk.page = .connect } else { model.settings = true } }
    }
    // short: as Settings says it, or where all of it is. A touch opens that page.
    static func words(_ status: CloudStatus) -> (title: String,detail: String?,short: String) {
        if status.otherAccount { return ("Another Apple Account","Choose what to do","Choose what to do") }
        let (title,short) = status.leftBehind ? ("TouchSafe Was Started Over","Type the new key, or begin again") : status.foreign ? ("iCloud Has Another Recovery Key","Type it, or begin again")
            : status.keyChanged ? ("Type the New Recovery Key","It was changed on another device") : status.older != nil ? ("Connect Your Other Device","It has another Recovery Key")
            : (status.unsent ? "Not sent to iCloud yet" : "iCloud","Settings says why")
        return (title,status.problem,short)
    }
}

extension View {
    // The pages of iCloud and its questions, over whatever is in front
    func cloudPages(when front: Bool) -> some View { modifier(CloudPages(front:front)) }
}
private struct CloudPages: ViewModifier {
    @Environment(AppModel.self) private var model
    let front: Bool
    func body(content: Content) -> some View {
        content
            .sheetOver(item:Binding(get:{ front ? model.desk.page : nil },set:{ if front { model.desk.page = $0 } })) { page in
                Group {
                    switch page { case .connect: ConnectPage(); case .password: PasswordPage(); case .devices: DevicesPage(); case .copies: CopiesPage(); case .pin: PinPage(); case .erase: ErasePage() }
                }
                .tint(Theme.accent).presentationBackground(Theme.paper).interactiveDismissDisabled(model.desk.working || page == .password || page == .pin)
                .messages(when:!model.showsCover)
            }
            .cloudQuestion(when:front && model.desk.page == nil)
    }
}
private extension View {
    func cloudQuestion(when front: Bool) -> some View { modifier(CloudQuestion(front:front)) }
    func page(top: CGFloat = 28) -> some View { foregroundStyle(Theme.ink).padding(.horizontal,Metrics.gap).padding(.top,top).padding(.bottom,Metrics.gap).column() }
}
private struct CloudQuestion: ViewModifier {
    @Environment(AppModel.self) private var model
    let front: Bool
    func body(content: Content) -> some View {
        content.overlay {
            if front, let question = model.desk.question {
                Panel(title:question.title,text:question.text(Date())) {
                    if let other = question.other {
                        // Three ways, one above the other: the strong one is still the safe one.
                        VStack(spacing:10) {
                            BigButton(question.go,kind:.plain) { Task { await model.answerCloud() } }
                            BigButton(other,kind:.plain) { model.openErase() }
                            BigButton(question.stay) { model.desk.question = nil }.padKey(.cancelAction)
                        }
                    } else {
                        BigButton(question.go,kind:.plain) { Task { await model.answerCloud() } }
                        BigButton(question.stay) { model.desk.question = nil }.padKey(.cancelAction)
                    }
                }
            }
        }
    }
}

// What iCloud holds right now, one state at a time, with the button that fits it
private struct ConnectPage: View {
    @Environment(AppModel.self) private var model
    @State private var finding = CloudFinding.looking
    @State private var typed = ""
    @State private var another = false                              // one touch connects, and the person types another key all the same
    private var other: Bool { model.desk.status.otherAccount }
    private var older: Bool { model.desk.status.older != nil }      // connected, and another device has an older password
    private var behind: Bool { model.desk.status.leftBehind }       // connected, and a Start Over elsewhere set its password aside
    private var foreign: Bool { model.desk.status.foreign }         // connected, and the files in iCloud have a key it never had
    private var changed: Bool { model.desk.status.keyChanged }      // connected, and another device changed the password
    private var busy: Bool { model.desk.working }
    private var asks: Bool { (needsPassword || types) && !busy }
    // On a Mac the window can be so low, or the letters so large, that what is above the field pushes it out of view. Then first
    // the sign goes, and when that is not enough, the field comes right after the title and the words below it.
    private enum Fit { case whole, noSign, fieldFirst }
    private enum Part { case title, text, field }
    @State private var room: CGFloat = 0                    // how high the page is above the buttons, and its parts
    @State private var high: [Part:CGFloat] = [:]
    private static let sign: CGFloat = 76, gap: CGFloat = 20, top: CGFloat = 28, less: (gap: CGFloat,top: CGFloat) = (14,16)
    private var fit: Fit {
        guard Device.now == .mac, asks, room > 0 else { return .whole }
        let parts = [Part.title,.text,.field].reduce(0) { $0+(high[$1] ?? 0) }
        return Self.top+Self.sign+4*Self.gap+parts <= room ? .whole : Self.less.top+3*Self.less.gap+parts <= room ? .noSign : .fieldFirst
    }
    private func measure(_ part: Part,less gap: CGFloat = 0,_ view: some View) -> some View { view.onGeometryChange(for:CGFloat.self) { $0.size.height-gap } action: { high[part] = $0 } }
    var body: some View {
        let fit = fit, last = fit == .fieldFirst, gap = fit == .whole ? Self.gap : Self.less.gap
        let words = measure(.text,Text(text).font(.title3).foregroundStyle(Theme.soft))
        ScrollView {
            VStack(spacing:gap) {
                if fit == .whole { Image(systemName:symbol).font(.system(size:60,weight:.medium)).foregroundStyle(Theme.accent).frame(height:Self.sign).accessibilityHidden(true) }
                // Measured as it is in its usual size, or the page would go back and forth between the two.
                Text(title).font(last ? .title2.bold() : .title.bold()).accessibilityAddTraits(.isHeader).frame(maxWidth:.infinity)
                    .background { measure(.title,Text(title).font(.title.bold()).fixedSize(horizontal:false,vertical:true)).hidden() }
                if !last { words }
                if waits || busy { ProgressView().controlSize(.large).accessibilityLabel("Working") }
                if asks {
                    measure(.field,less:gap,VStack(spacing:gap) {
                        PasswordField(text:$typed) { use(typed) }
                        BigPasteButton([.plainText]) { copied in Task { if let text = try? await Incoming.text(copied) { typed = text; use(text) } } }
                    })
                }
                if let problem = model.desk.problem { ProblemLabel(problem) }
                if last { words }
                if mayType, !busy { QuietChoice(title:another ? "Use the Key from iCloud Keychain" : "Type Another Recovery Key") { (another,typed) = (!another,"") } }
                if mayStartOver { QuietChoice(lead:"Lost your Recovery Key?",title:"Start Over in iCloud",question:filesAway ? .startOverWithout : .startOver) }
            }
            .multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
            .page(top:fit == .whole ? Self.top : Self.less.top)
        }
        .onGeometryChange(for:CGFloat.self) { $0.size.height } action: { room = $0 }
        .paper()
        .safeAreaInset(edge:.bottom,spacing:0) { if model.desk.question == nil { BottomBar { buttons } } }
        .cloudQuestion(when:true)
        .task { for await answer in model.searchCloud() where answer != finding { finding = answer; AccessibilityNotification.Announcement(title).post() } }
    }
    private var needsPassword: Bool { switch finding { case .needsPassword, .asksPassword, .unproven, .missing: return true; default: return false } }
    // A key that was replaced still gives the items that it opens, so it can be typed beside one that connects by itself.
    private var mayType: Bool { if case .ready = finding { return !model.desk.status.on }; return false }
    private var types: Bool { mayType && another }
    // Only on a device that is not connected and finds files that it cannot open. A connected one turns iCloud off first.
    private var mayStartOver: Bool {
        guard !busy, !model.desk.status.on else { return false }
        if model.desk.halfAside { return finding != .off }      // to finish it, whatever is left at the top
        switch finding { case .needsPassword(let n), .asksPassword(let n), .missing(let n): return n > 0; case .unproven: return true; default: return false }
    }
    private var filesAway: Bool { if case .missing = finding { return true }; return false }
    private var waits: Bool { switch finding { case .looking, .downloading: return true; default: return false } }
    private var symbol: String {
        switch finding { case .off: return "icloud.slash"; case .looking, .nothing: return "icloud"; case .downloading: return "icloud.and.arrow.down"; case .ready: return "checkmark.icloud"; case .needsPassword, .asksPassword, .unproven, .missing: return "key.icloud" }
    }
    private var title: String {
        if busy { return "Connecting" }
        if other, finding != .off { return "This is another Apple Account" }
        if behind, finding != .off { return "TouchSafe was started over" }
        if foreign, finding != .off { return "iCloud has another Recovery Key" }
        if changed, finding != .off { return "Your Recovery Key was changed" }
        if older, finding != .off { return "Your other device is here" }
        if model.desk.status.gone, finding == .nothing { return "Your iCloud copy was deleted" }
        switch finding {
        case .off: return "iCloud Drive is off"
        case .looking: return "Looking in iCloud"
        case .downloading: return "Getting your items"
        case .ready(0): return "Your items are on their way"
        case .ready: return "Your items are in iCloud"
        case .needsPassword, .unproven, .missing: return "One more step"
        case .asksPassword: return "\(model.unlockName) was changed"
        case .nothing: return "Your items on all your devices"
        }
    }
    private var text: String {
        if busy { return "Your items appear in a moment." }
        let missing = model.desk.status.onlyInOther, only = missing == 0 ? "" : missing == 1 ? " 1 picture is only in the old iCloud." : " \(missing) pictures are only in the old iCloud."
        if other, finding == .nothing { return "Your items were kept in the iCloud of another account. Nothing was sent to this one.\(only) Do you want to use this iCloud now?" }
        if other, finding != .off { return "Your items were kept in the iCloud of another account. This one has TouchSafe files too.\(only) Connect to bring both together, or sign in with the old account again." }
        if changed, finding != .off {
            let start = "The Recovery Key was changed on another device. Connect with the new one, and this \(Device.name) seals its files in iCloud again with it. Nothing is lost."
            switch finding { case .needsPassword, .asksPassword, .missing: return start+" Type it. A device that has it shows it in Settings, under Recovery Key. "+CloudWords.notUsed+" "+CloudWords.noneHasIt; default: return start }
        }
        if behind, finding != .off {
            let start = "TouchSafe in iCloud was started over on another device. Nothing was erased, and your items here are kept."
            if case .ready = finding { return start+" Connect with the new Recovery Key, and they come together with the others." }
            return start+" Type the new Recovery Key to connect. The device that has it shows it in Settings, under Recovery Key. "+CloudWords.noneHasIt
        }
        if foreign, finding != .off {
            let start = "The files in iCloud now use a Recovery Key that this \(Device.name) never had. Your items here are kept.", removed = " If this \(Device.name) was removed on another device, connecting makes it start as new, unless something here never reached your other devices."
            if case .ready = finding { return start+" Connect with it, and they come together with what is there."+removed }
            return start+" Type that Recovery Key to connect. A device that is connected shows it in Settings, under Recovery Key. "+CloudWords.noneHasIt+removed
        }
        if model.desk.status.gone, finding == .nothing { return "It was deleted on another device or in your iCloud settings. Your items here are kept. Turn On begins a new iCloud copy with a new Recovery Key, and your items here go into it." }
        if older, finding != .off {
            let start = "Both devices made a Recovery Key before they found each other. Connect, and your items come together with the older Recovery Key. Nothing is lost."
            switch finding { case .needsPassword, .asksPassword, .missing: return start+" Type that Recovery Key. On your other device it is in Settings, under Recovery Key. "+CloudWords.notUsed; default: return start }
        }
        switch finding {
        case .off: return CloudWords.off
        case .looking: return "This can take a minute on a new \(Device.name)."
        case .downloading(let n): return n == 1 ? "1 file is on its way." : "\(n) files are on their way."
        case .ready(0): return "The Recovery Key is here already. Connect now, and your items appear as soon as iCloud brings them."
        case .ready: return "They are encrypted. Connect to use them on this \(Device.name)."
        case .needsPassword: return CloudWords.needsKey
        case .unproven: return CloudWords.unproven
        case .missing: return CloudWords.missing
        case .asksPassword: return "Type your Recovery Key once. Then this \(Device.name) connects."
        case .nothing: return "TouchSafe keeps them in your own iCloud, encrypted, so only you can read them. A new device gets them from there, and they are safe when this \(Device.name) is lost."
        }
    }
    @ViewBuilder private var buttons: some View {
        let later = BigButton("Not Now",kind:.plain) { model.desk.page = nil }.disabled(busy).padKey(.cancelAction,when:!busy)
        switch finding {
        case .looking, .downloading: later
        case .off: later; BigButton("Open Settings",symbol:"gear") { model.openSettings() }
        case .ready where types: later; BigButton("Connect",symbol:"icloud",busy:busy) { use(typed) }.disabled(typed.isEmpty)
        case .ready: later; BigButton("Connect",symbol:"icloud",busy:busy) { Task { await model.connect(password:nil) } }.padKey(.defaultAction)
        case .needsPassword, .asksPassword, .unproven, .missing: later; BigButton("Connect",symbol:"icloud",busy:busy) { use(typed) }.disabled(typed.isEmpty)
        case .nothing where other: later; BigButton("Use It",symbol:"icloud",busy:busy) { Task { await model.useThisAccount() } }.padKey(.defaultAction)
        case .nothing: later; BigButton("Turn On",symbol:"icloud",busy:busy) { Task { await model.startCloud() } }.padKey(.defaultAction)
        }
    }
    // A key that was replaced is asked about, and stays in no field after that.
    private func use(_ password: String) { if !password.isEmpty { Task { await model.connect(password:password); if model.desk.question != nil { (typed,another) = ("",false) } } } }
}

// Delete the iCloud Copy: what it erases, what still needs the copy, and the result. See CloudDesk.erase and Design/PHOTOS.md.
private struct ErasePage: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let desk = model.desk, rest = !desk.status.on && desk.status.unfinished
        ScrollView {
            VStack(alignment:.leading,spacing:20) {
                if let erased = desk.erased {
                    Text(!erased.finished ? "The iCloud copy is partly deleted" : "The iCloud copy is deleted").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    Text(erased.words).font(.title3)
                    Text("Your items stay on this \(Device.name), and iCloud is off here. You can turn it on again at any time, as a new start with a new Recovery Key.").font(.title3).foregroundStyle(Theme.soft)
                } else {
                    Text(rest ? "Delete the rest of the iCloud copy?" : "Delete the iCloud copy?").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    Text("Everything TouchSafe keeps in your iCloud is erased: the files of your devices, the daily backups, all pictures and files, and any Set Aside folders. This cannot be undone.").font(.title3)
                    Text("Your items, pictures and files stay on this \(Device.name). Your other devices keep their own items, but stop syncing.").font(.title3).foregroundStyle(Theme.soft)
                    if !rest { needs(desk.erase) }
                }
                if let problem = desk.problem { ProblemLabel(problem) }
            }
            .fixedSize(horizontal:false,vertical:true).page()
        }
        .paper().cloudQuestion(when:true)
        .safeAreaInset(edge:.bottom,spacing:0) {
            if desk.question == nil {
                BottomBar {
                    if desk.erased != nil { BigButton("Done") { model.desk.page = nil }.padKey(.cancelAction) } else {
                        BigButton("Cancel",kind:.plain) { model.desk.page = nil }.disabled(desk.working).padKey(.cancelAction,when:!desk.working)
                        BigButton(rest ? "Delete the Rest" : "Delete",symbol:"trash",busy:desk.working) { Task { await model.eraseCloud(rest:rest) } }
                            .disabled(!rest && desk.erase?.mayErase != true)
                    }
                }
            }
        }
    }
    // What still needs the iCloud copy. Delete stays unavailable until nothing does.
    @ViewBuilder private func needs(_ check: EraseCheck?) -> some View {
        if let check {
            if let problem = check.problem { ProblemLabel(problem) }
            if !check.devices.isEmpty {
                Text(check.devices.count == 1 ? "This device may still use iCloud. Turn iCloud off there first, or remove it here." : "These devices may still use iCloud. Turn iCloud off on each first, or remove it here.")
                    .font(.title3.weight(.semibold))
                ForEach(check.devices) { device in
                    VStack(alignment:.leading,spacing:12) {
                        VStack(alignment:.leading,spacing:2) {
                            Text(device.name).font(.title3.weight(.semibold))
                            Text(device.lastSeen.map { "Last used \($0.formatted(date:.abbreviated,time:.omitted))" } ?? "Not in iCloud right now").font(.body).foregroundStyle(Theme.soft)
                        }
                        .accessibilityElement(children:.combine)
                        BigButton("Remove",kind:.plain) { Task { await model.askRemove(device) } }.disabled(model.desk.working).accessibilityLabel("Remove \(device.name)")
                    }
                    .frame(maxWidth:.infinity,alignment:.leading).padding(16).slab()
                }
            }
            if check.notHere > 0 {
                ProblemLabel("\(check.notHere == 1 ? "1 picture or file" : "\(check.notHere) pictures and files") of your items \(check.notHere == 1 ? "has" : "have") not arrived on this \(Device.name) yet, and iCloud may have the only other copy. Wait until they are here.")
            }
            if check.mayErase { Label("No other device uses iCloud now.",systemImage:"checkmark.circle").font(.title3).foregroundStyle(Theme.ink) }
            else { QuietChoice(title:"Check Again") { model.checkErase() } }
        } else {
            WorkingLabel("Looking at your devices in iCloud…")
        }
    }
}

// A quiet choice below the rest of a page, for something done rarely. With a question it asks first, see CloudDesk.Question.
private struct QuietChoice: View {
    @Environment(AppModel.self) private var model
    let lead: String?, title: String, question: CloudDesk.Question?, act: () -> Void
    init(lead: String? = nil,title: String,question: CloudDesk.Question) { (self.lead,self.title,self.question,act) = (lead,title,question,{}) }
    init(title: String,_ act: @escaping () -> Void) { (lead,self.title,question,self.act) = (nil,title,nil,act) }
    var body: some View {
        VStack(spacing:0) {
            if let lead { Text(lead).font(.body).foregroundStyle(Theme.soft) }
            Button { model.desk.problem = nil; if let question { model.desk.question = question } else { act() } } label: {
                Text(title).font(.body.weight(.semibold)).foregroundStyle(Theme.accent)
                    .frame(maxWidth:.infinity,minHeight:Metrics.target).contentShape(Rectangle())
            }
            .buttonStyle(.plain).hoverEffect(.highlight)
        }
        .padding(.top,8)
    }
}

struct PasswordField: View {
    @Binding var text: String
    let done: () -> Void
    var body: some View {
        TextField("",text:$text,prompt:Text("Recovery Key").foregroundStyle(Theme.soft))
            .textFieldStyle(.plain).font(.system(.title3,design:.monospaced)).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
            .autocorrectionDisabled().textInputAutocapitalization(.characters).submitLabel(.done).onSubmit(done)
            .padding(.horizontal,16).frame(minHeight:Metrics.button)
            .background(Theme.raised,in:RoundedRectangle(cornerRadius:Metrics.corner,style:.continuous))        // also seen on a dark sheet
            .overlay(RoundedRectangle(cornerRadius:Metrics.corner,style:.continuous).strokeBorder(Theme.hairline,lineWidth:1))
            .accessibilityLabel("Recovery Key")
    }
}

// Right after iCloud was turned on, and from Settings
private struct PasswordPage: View {
    @Environment(AppModel.self) private var model
    private func rows(_ password: String) -> String {       // two rows of three groups
        let groups = password.split(separator:"-")
        return groups.count == 6 ? groups.prefix(3).joined(separator:"-")+"-\n"+groups.suffix(3).joined(separator:"-") : password
    }
    var body: some View {
        let saved = model.desk.status.passwordSaved
        ScrollView {
            VStack(alignment:.leading,spacing:20) {
                Text("Your Recovery Key").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                Text(saved ? "It opens your items on a new device and after \(model.unlockName) was changed." : CloudWords.keyNotSaved)
                    .font(.title3).foregroundStyle(Theme.soft)
                // The key lives in the model, so the cover that Face ID's question brings and takes away leaves it in view.
                // Touched, it is covered again; it also covers itself after two or five minutes, when the screen is
                // recorded or mirrored, and at a lock (CloudModel.hold).
                if let key = model.desk.key, !model.showsCover {
                    Button { model.hideRecoveryKey() } label: {
                        Text(rows(key)).font(.system(.title2,design:.monospaced).weight(.semibold)).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                            .frame(maxWidth:.infinity,alignment:.leading).padding(20).slab()
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children:.ignore)
                    .accessibilityLabel("Recovery Key").accessibilityValue(key.map(String.init).joined(separator:" ")).accessibilityHint("Covers it").accessibilityAddTraits(.isButton)
                    .privacySensitive()
                    BigButton("Copy",symbol:"doc.on.doc",kind:.plain) { Task { await model.copyRecoveryKey() } }
                    Text(CloudDesk.keyNote(saved:saved)).font(.body).foregroundStyle(Theme.soft)
                } else if model.desk.waiting {
                    WorkingLabel("Waiting for \(model.unlockName)…")
                } else { BigButton("Show Recovery Key",symbol:"eye",kind:.plain) { Task { await model.showRecoveryKey() } } }
                Text("It is not your Apple password.").font(.body).foregroundStyle(Theme.soft)
                if let problem = model.desk.problem { ProblemLabel(problem) }
                if mayChange { QuietChoice(title:"Change Recovery Key",question:.changeKey) }
            }
            .fixedSize(horizontal:false,vertical:true).page()
        }
        .paper()
        .safeAreaInset(edge:.bottom,spacing:0) {
            if model.desk.question == nil {
                BottomBar {
                    if saved { BigButton("Done") { model.desk.page = nil }.padKey(.cancelAction) } else {
                        BigButton("Later",kind:.plain) { model.desk.page = nil }.padKey(.cancelAction)
                        BigButton("Saved",symbol:"checkmark",busy:model.desk.working) { Task { await model.passwordIsSaved() } }
                    }
                }
            }
        }
        .cloudQuestion(when:true)
    }
    // Only while this device is connected and nothing else waits for the person about iCloud.
    private var mayChange: Bool {
        let status = model.desk.status
        return status.on && !status.otherAccount && !status.leftBehind && !status.foreign && status.older == nil && !model.desk.working
    }
}

// Every device that may still use iCloud. This one can be renamed, and the name reaches the others. Another one can be
// removed, after Face ID or Touch ID and a warning; this one turns iCloud off instead.
private struct DevicesPage: View {
    @Environment(AppModel.self) private var model
    @State private var renaming = false         // this device's name is being typed
    @State private var typed = ""
    @FocusState private var typing: Bool
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:0) {
                Text("Devices").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                Text("Remove a device only when you do not use it anymore.").font(.title3).foregroundStyle(Theme.soft).padding(.top,6).padding(.bottom,20)
                if model.desk.devices.isEmpty, model.desk.loading { WorkingLabel("Looking at your devices in iCloud…").padding(.bottom,16) }
                ForEach(model.desk.devices) { device in
                    VStack(alignment:.leading,spacing:12) {
                        if device.isThis, renaming { field } else {
                            VStack(alignment:.leading,spacing:2) {
                                Text(device.name).font(.title3.weight(.semibold))
                                Text(device.isThis ? "This device" : device.seen).font(.body).foregroundStyle(Theme.soft)
                            }
                            .accessibilityElement(children:.combine)
                        }
                        if device.isThis {
                            if !renaming {
                                BigButton("Rename",symbol:"pencil",kind:.plain) { (typed,renaming,typing) = (device.name,true,true) }.accessibilityLabel("Rename \(device.name)")
                                Text("To stop syncing this \(Device.name), turn iCloud off in Settings.").font(.body).foregroundStyle(Theme.soft).fixedSize(horizontal:false,vertical:true)
                            }
                        } else {
                            BigButton("Remove",kind:.plain) { Task { await model.askRemove(device) } }.disabled(model.desk.working).accessibilityLabel("Remove \(device.name)")
                        }
                    }
                    .frame(maxWidth:.infinity,alignment:.leading).padding(16).slab().padding(.bottom,12)
                }
                if let problem = model.desk.problem { ProblemLabel(problem) }
            }
            .fixedSize(horizontal:false,vertical:true).page()
        }
        .paper().cloudQuestion(when:true)
        .safeAreaInset(edge:.bottom,spacing:0) {
            if model.desk.question == nil {
                BottomBar {
                    if renaming {
                        BigButton("Cancel",kind:.plain) { (renaming,typing) = (false,false); model.desk.problem = nil }.disabled(model.desk.working).padKey(.cancelAction,when:!model.desk.working)
                        BigButton("Save",symbol:"checkmark",busy:model.desk.working) { save() }.disabled(DeviceLabel.tidy(typed) == nil)
                    } else { BigButton("Done") { model.desk.page = nil }.padKey(.cancelAction) }
                }
            }
        }
    }
    private var field: some View {
        VStack(alignment:.leading,spacing:6) {
            Text("Name of this \(Device.name)").font(.body.weight(.semibold)).foregroundStyle(Theme.soft)
            TextField("",text:$typed,prompt:Text("Name").foregroundStyle(Theme.soft))
                .textFieldStyle(.plain).font(.title3).foregroundStyle(Theme.ink)
                .autocorrectionDisabled().textInputAutocapitalization(.words).submitLabel(.done).onSubmit(save)
                .focused($typing)
                .onChange(of:typed) { if typed.count > DeviceLabel.longest { typed = String(typed.prefix(DeviceLabel.longest)) } }
                .padding(.horizontal,16).frame(minHeight:Metrics.button)
                .background(Theme.raised,in:RoundedRectangle(cornerRadius:Metrics.corner,style:.continuous))
                .overlay(RoundedRectangle(cornerRadius:Metrics.corner,style:.continuous).strokeBorder(Theme.hairline,lineWidth:1))
                .accessibilityLabel("Name of this \(Device.name)")
            Text("Your other devices show it once they are connected.").font(.body).foregroundStyle(Theme.soft).fixedSize(horizontal:false,vertical:true)
        }
    }
    private func save() {
        guard renaming, !model.desk.working else { return }
        Task { if await model.renameDevice(typed) { (renaming,typing) = (false,false) } }
    }
}

private struct CopiesPage: View {
    @Environment(AppModel.self) private var model
    @State private var open: DailyCopy?
    @State private var items: [Item] = []
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:0) {
                Text(open.map { day($0) } ?? "Daily Backups").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                Text(open == nil ? "One for each day with changes, the last 30. Open one to bring an item back." : "Touch an item to bring it back into your list.").font(.title3).foregroundStyle(Theme.soft).padding(.top,6).padding(.bottom,20)
                if let problem = model.desk.problem { ProblemLabel(problem).padding(.bottom,16) }
                if let copy = open {
                    let gone = items.filter { item in !model.items.contains { $0.id == item.id } }
                    if gone.isEmpty { Text("Everything in this backup is in your list.").font(.title3) } else { list(gone.map { ($0.id.uuidString,$0.shownTitle,$0.kind.title) }) { id in if let item = gone.first(where:{ $0.id.uuidString == id }) { Task { await model.bring(item,from:copy) } } } }
                } else if model.desk.copies.isEmpty { if model.desk.loading { WorkingLabel("Looking for daily backups in iCloud…") } else { Text("There is no daily backup yet.").font(.title3) } } else {
                    list(model.desk.copies.map { ($0.id,day($0),nil) }) { id in if let copy = model.desk.copies.first(where:{ $0.id == id }) { Task { items = await model.items(in:copy) ?? []; open = copy } } }
                }
            }
            .fixedSize(horizontal:false,vertical:true).page()
        }
        .paper()
        .safeAreaInset(edge:.bottom,spacing:0) { if model.desk.question == nil { BottomBar { if open != nil { BigButton("Back",kind:.plain) { open = nil }.padKey(.cancelAction) }; BigButton("Done",busy:model.desk.working) { model.desk.page = nil }.padKey(.cancelAction,when:open == nil) } } }
        .cloudQuestion(when:true)
    }
    private func list(_ rows: [(id: String,title: String,detail: String?)],_ action: @escaping (String) -> Void) -> some View {
        VStack(spacing:0) { ForEach(rows,id:\.id) { row in if row.id != rows.first?.id { Hairline().padding(.leading,16) }; CloudLine(title:row.title,detail:row.detail) { action(row.id) } } }.slab()
    }
    private func day(_ copy: DailyCopy) -> String { var style = Date.FormatStyle(date:.long,time:.omitted); style.timeZone = TimeZone(identifier:"UTC")!; return copy.day.formatted(style) }
}

// In place of the lock screen's button after the enrolled faces changed
struct NewFaceEntry: View {
    @Environment(AppModel.self) private var model
    @State private var typed = ""
    @State private var problem: String?
    @State private var busy = false
    var body: some View {
        VStack(spacing:12) {
            if let problem { ProblemLabel(problem) }
            PasswordField(text:$typed,done:open)
            BigPasteButton([.plainText]) { copied in Task { if let text = try? await Incoming.text(copied) { typed = text; open() } } }
            BigButton("Open",symbol:"lock.open",busy:busy,action:open).disabled(typed.isEmpty)
        }
    }
    private func open() {
        guard !busy, !typed.isEmpty else { return }
        (busy,problem) = (true,nil)
        Task { defer { busy = false }; do { try await model.prove(typed); typed = "" } catch { problem = error.localizedDescription; AccessibilityNotification.Announcement(error.localizedDescription).post() } }
    }
}

private extension Incoming {
    static func text(_ copied: [NSItemProvider]) async throws -> String {
        guard let item = copied.first(where:{ $0.canLoadObject(ofClass:NSString.self) }) else { throw Trouble("There is no text on the clipboard. Copy it again.") }
        return try await withCheckedThrowingContinuation { answer in
            _ = item.loadObject(ofClass:NSString.self) { text,problem in
                if let text = text as? String { answer.resume(returning:CardWords.edges(text)) } else { answer.resume(throwing:problem ?? Trouble("The text did not arrive. Try again.")) }
            }
        }
    }
}
