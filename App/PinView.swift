import SwiftUI

// The Access PIN: its field on the door, its row in the settings and its page. What it does is in Core/PinModel.swift.

// Digits only, covered, in the middle. Nothing in it is ever kept or said.
struct PinField: View {
    let title: String
    @Binding var text: String
    let done: () -> Void
    var body: some View {
        SecureField("",text:$text,prompt:Text(title).font(.title3).foregroundStyle(Theme.soft))
            .textFieldStyle(.plain).font(.system(.title2,design:.monospaced).weight(.semibold)).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
            .keyboardType(.numberPad).autocorrectionDisabled().onSubmit(done)
            .onChange(of:text) { _,typed in
                let digits = String(typed.filter { $0.isASCII && $0.isNumber }.prefix(PinGuard.most))
                if digits != typed { text = digits }
            }
            .padding(.horizontal,16).frame(minHeight:Metrics.button)
            .background(Theme.raised,in:RoundedRectangle(cornerRadius:Metrics.corner,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:Metrics.corner,style:.continuous).strokeBorder(Theme.hairline,lineWidth:1))
            .accessibilityLabel(title)
    }
}

// On the door, in place of the big button
struct PinEntry: View {
    @Environment(AppModel.self) private var model
    @State private var typed = ""
    @FocusState private var focused: Bool
    private var waits: Bool { if case .ready = model.pin.state { return false } else { return true } }
    var body: some View {
        VStack(spacing:10) {
            if !waits { PinField(title:"Access PIN",text:$typed,done:open).focused($focused) }
            BigButton("Open",symbol:"lock.open",busy:model.pin.busy,action:open).disabled(waits || !PinGuard.digits(typed))
            if model.asksBackupPassword { BigButton("Use Recovery Key",symbol:"key",kind:.plain) { model.leavePin() } } else {
                BigButton("Use \(model.unlockName)",symbol:model.unlockName == "Touch ID" ? "touchid" : "faceid",kind:.plain) {
                    model.leavePin()
                    if model.step == .unlock { Task { await model.takeStep() } }
                }
            }
        }
        .onAppear { focused = !waits }
        .onChange(of:model.pin.problem) { _,problem in if let problem { typed = ""; AccessibilityNotification.Announcement(problem).post() } }
    }
    private func open() {
        guard !waits, !model.pin.busy, PinGuard.digits(typed) else { return }
        let pin = typed
        typed = ""
        Task { await model.open(pin:pin) }
    }
}

// A group of the settings
struct PinRows: View {
    @Environment(AppModel.self) private var model
    let signs: CGFloat
    var body: some View {
        Text("Unlock").sectionTitle()
        Button { model.openPin() } label: {
            HStack(spacing:14) {
                Image(systemName:"circle.grid.3x3").font(.title3.weight(.medium)).foregroundStyle(Theme.accent).frame(width:signs).accessibilityHidden(true)
                VStack(alignment:.leading,spacing:2) {
                    Text("Access PIN").font(.title3).foregroundStyle(Theme.ink)
                    Text(model.pin.state.isOn ? "On" : "Off").font(.body).foregroundStyle(Theme.soft)
                }
                .frame(maxWidth:.infinity,alignment:.leading)
                Image(systemName:"chevron.right").font(.body.weight(.semibold)).foregroundStyle(Theme.faint).accessibilityHidden(true)
            }
            .padding(.horizontal,16).padding(.vertical,10).frame(minHeight:Metrics.row)
        }
        .buttonStyle(RowStyle())
        .accessibilityLabel("Access PIN").accessibilityValue(model.pin.state.isOn ? "On" : "Off")
        .slab()
        .task { await model.refreshPin() }
    }
}

// Set, change or turn off. Offered once right after the vault was made.
struct PinPage: View {
    private enum Spot { case one, two }
    @Environment(AppModel.self) private var model
    @FocusState private var spot: Spot?
    @State private var changing = false
    @State private var first = ""
    @State private var again = ""
    @State private var asksOff = false
    private var on: Bool { model.pin.state.isOn }
    private var asking: Bool { !on || changing }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                Text("Access PIN").font(.largeTitle.bold()).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                if asking {
                    words("A PIN of at least \(PinGuard.least) digits that opens TouchSafe when \(model.unlockName) does not recognize you or cannot be used right now. \(model.unlockName) stays the first way in.")
                    Label { Text("Do not use your \(Device.name) \(Device.passcode). Somebody who has seen you type it could then open your items too.").fixedSize(horizontal:false,vertical:true) } icon: { Image(systemName:"hand.raised") }
                        .font(.title3.weight(.medium)).foregroundStyle(Theme.ink).padding(16).frame(maxWidth:.infinity,alignment:.leading).slab()
                    VStack(spacing:12) {
                        PinField(title:changing ? "New Access PIN" : "Access PIN",text:$first) { spot = .two }.focused($spot,equals:.one)
                        PinField(title:"The same PIN again",text:$again,done:save).focused($spot,equals:.two)
                    }
                    words("After \(PinGuard.firstWait) wrong tries TouchSafe makes you wait. After \(PinGuard.limit) the PIN is turned off until \(model.unlockName) opens your items again. The PIN stays on this \(Device.name) and never goes to iCloud.")
                } else {
                    words("Your Access PIN is on. It opens TouchSafe on this \(Device.name) when \(model.unlockName) does not recognize you or cannot be used right now. With iCloud on it also opens TouchSafe after your \(model.unlockName) was changed, as the Recovery Key does.")
                    BigButton("Change Access PIN",symbol:"circle.grid.3x3",kind:.plain) { (changing,first,again) = (true,"","") ; model.pin.problem = nil }
                    BigButton("Turn Off Access PIN",symbol:"xmark.circle",kind:.plain) { asksOff = true }
                }
                if let problem = model.pin.problem { ProblemLabel(problem) }
            }
            .frame(maxWidth:.infinity,alignment:.leading)
            .padding(.horizontal,Metrics.gap).padding(.top,28).padding(.bottom,Metrics.gap)
            .column()
        }
        .scrollDismissesKeyboard(.interactively)
        .paper()
        .safeAreaInset(edge:.bottom,spacing:0) {
            BottomBar {
                if asking {
                    BigButton(model.pin.offering ? "Not Now" : "Cancel",kind:.plain) { if changing { changing = false; model.pin.problem = nil } else { model.closePin() } }.padKey(.cancelAction,when:!asksOff)
                    BigButton("Save",symbol:"checkmark",busy:model.pin.busy,action:save).disabled(first.isEmpty || again.isEmpty)
                } else { BigButton("Done") { model.closePin() }.padKey(.cancelAction,when:!asksOff) }
            }
        }
        .question("Turn off the Access PIN?","Then only \(model.unlockName) opens TouchSafe on this \(Device.name). You can set a new PIN at any time.",shown:$asksOff,stay:"Keep It",go:"Turn Off") {
            Task { await model.turnOffPin() }
        }
        .onChange(of:model.pin.problem) { _,problem in if let problem { AccessibilityNotification.Announcement(problem).post() } }
        .onChange(of:model.showsCover) { (first,again) = ("","") }
    }
    private func words(_ text: String) -> some View { Text(text).font(.title3).foregroundStyle(Theme.soft).fixedSize(horizontal:false,vertical:true) }
    private func save() {
        guard !first.isEmpty, !again.isEmpty else { return }
        spot = nil
        let (one,two) = (first,again)
        Task {
            guard await model.setPin(one,two) else { return }
            (first,again,changing) = ("","",false)
            if model.pin.offering { model.closePin() }
        }
    }
}
