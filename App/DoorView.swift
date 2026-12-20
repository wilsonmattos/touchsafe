import SwiftUI

// What everybody sees before the cards: the app's sign with the things it keeps closed behind it,
// and one big button. When something is wrong it says what, and the button is the way out.
struct DoorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.horizontalSizeClass) private var width
    @ScaledMetric(relativeTo:.title3) private var sign: CGFloat = 24       // as wide as the widest symbol in front of the words
    @State private var asks = false
    private var isWide: Bool { width == .regular }
    // With the words, not at the far end of an iPad. And the field for the password with its buttons is too tall to stay at the bottom in the largest letters.
    private var flows: Bool { isWide || (model.asksBackupPassword || entersPin) && size.isAccessibilitySize }
    private var entersPin: Bool { model.offersPin && model.pin.entry }
    // The plain cover: nothing to read and nothing to touch.
    static var closed: some View { VStack(spacing:28) { Keeper(); name }.frame(maxWidth:.infinity,maxHeight:.infinity).background(Ground()) }
    private static var name: some View { Text("TouchSafe").font(.largeTitle.bold()).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader) }
    var body: some View {
        GeometryReader { space in
            ScrollView {
                VStack(spacing:36) {
                    words
                    if flows { buttons }
                }
                .padding(24).frame(maxWidth:480).frame(maxWidth:.infinity,minHeight:space.size.height)      // in the middle while it fits
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Ground())
        .safeAreaInset(edge:.bottom,spacing:0) { if !flows { buttons.padding(.horizontal,24).padding(.vertical,12).background(Theme.paper.ignoresSafeArea()).fade(Theme.paper,shown:size.isAccessibilitySize) } }
        .question("Start again without these items?","The old items and pictures are kept in a folder on this \(Device.name), but TouchSafe cannot open them again.",
                  shown:$asks,stay:"Cancel",go:"Start Empty") { Task { await model.startAgain() } }
        .onChange(of:model.problem) {
            if let words = model.problemWords { AccessibilityNotification.Announcement("\(words.title). \(words.text)").post() }
        }
        #if DEBUG
        .onChange(of:model.offersPin,initial:true) { if Demo.screen == .pin, model.offersPin { model.usePin() } }
        #endif
    }
    private var buttons: some View {
        VStack(spacing:10) {
            if entersPin { PinEntry() } else if model.asksBackupPassword { NewFaceEntry() } else {
                BigButton(model.step.title,symbol:model.step.symbol(model.unlockName)) { Task { await model.takeStep() } }
            }
            // After the faces changed the PIN opens as the Recovery Key does.
            if model.offersPin && !entersPin { BigButton("Use Access PIN",symbol:"circle.grid.3x3",kind:.plain) { model.usePin() } }
            if model.mayStartAgain && !entersPin { BigButton(model.asksBackupPassword ? "I Don\u{2019}t Have It" : "Start Again",symbol:"arrow.counterclockwise",kind:.plain) { asks = true } }
        }
    }
    @ViewBuilder private var words: some View {
        VStack(spacing:28) {
            if !size.isAccessibilitySize { Keeper() }
            VStack(spacing:8) {
                Self.name
                if model.problemWords == nil && !model.isFirst { Text("Your items are locked.").font(.title3).foregroundStyle(Theme.soft) }
            }
            if entersPin {
                VStack(spacing:8) {
                    Text("Enter your Access PIN").font(.title2.weight(.semibold))
                    Text(model.pin.problem ?? model.pinWords ?? "The PIN you chose for TouchSafe, not your \(Device.name) \(Device.passcode).").font(.title3).foregroundStyle(Theme.soft)
                }
                .accessibilityElement(children:.combine)
            } else if let words = model.problemWords {
                VStack(spacing:8) {
                    Text(words.title).font(.title2.weight(.semibold))
                    Text(words.text).font(.title3).foregroundStyle(Theme.soft)
                }
                .accessibilityElement(children:.combine)
            } else if model.isFirst {
                VStack(alignment:.leading,spacing:16) {
                    fact("rectangle.stack","Cards, IDs, bank accounts and files, with their pictures.")
                    fact("faceid","Only you can open them, with \(model.unlockName) or an Access PIN you choose.",model.unlockName == "Touch ID" ? "touchid" : nil)
                    fact("hand.raised","No account and no server. They are kept on this \(Device.name)\(model.hasCloud ? ", and encrypted in your own iCloud if you like" : "").")
                }
                .multilineTextAlignment(.leading)
            }
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(Theme.ink)
        .fixedSize(horizontal:false,vertical:true)
    }
    private func fact(_ symbol: String,_ text: String,_ other: String? = nil) -> some View {
        HStack(alignment:.firstTextBaseline,spacing:14) {
            Image(systemName:other ?? symbol).foregroundStyle(Theme.accent).frame(width:max(32,sign)).accessibilityHidden(true)
            Text(text).frame(maxWidth:.infinity,alignment:.leading)
        }
        .font(.title3)
    }
}

struct Ground: View {
    var body: some View {
        Theme.paper.overlay(alignment:.top) { LinearGradient(colors:[Theme.mark[0].opacity(0.30),Theme.mark[0].opacity(0)],startPoint:.top,endPoint:.bottom).frame(height:560) }
            .ignoresSafeArea()
    }
}

// The app's sign, with a passport and a card behind it. They are the same for everybody.
private struct Keeper: View {
    private static let passport = Item(kind:.passport), license = Item(kind:.license)
    var body: some View {
        ZStack {
            Likeness(Self.passport).frame(width:104).lying(2).rotationEffect(.degrees(-9)).offset(x:-96,y:-4)
            Likeness(Self.license).frame(width:158).lying(2).rotationEffect(.degrees(9)).offset(x:74,y:2)
            AppMark(size:124).lying(3)
        }
        .frame(height:170)
        .accessibilityHidden(true)
    }
}
