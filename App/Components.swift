import SwiftUI

struct BigButton: View {
    enum Kind { case main, plain, night }
    let title: String, symbol: String?, kind: Kind, busy: Bool, tight: BigLabel.Tight, action: () -> Void
    init(_ title: String,symbol: String? = nil,kind: Kind = .main,busy: Bool = false,tight: BigLabel.Tight = .roomy,action: @escaping () -> Void) {
        self.title = title; self.symbol = symbol; self.kind = kind; self.busy = busy; self.tight = tight; self.action = action
    }
    var body: some View {
        Button { if !busy { action() } } label: { BigLabel(title,symbol:symbol,busy:busy,tight:tight) }
            .buttonStyle(BigStyle(kind:kind))
            .accessibilityLabel(title)
            .accessibilityValue(busy ? "Working" : "")
    }
}

struct BigLabel: View {
    // What a button that shares its row shows at the largest text sizes, where both would not fit.
    enum Tight { case roomy, word, symbol }
    @Environment(\.dynamicTypeSize) private var size
    let title: String, symbol: String?, busy: Bool, tight: Tight
    init(_ title: String,symbol: String? = nil,busy: Bool = false,tight: Tight = .roomy) { self.title = title; self.symbol = symbol; self.busy = busy; self.tight = tight }
    var body: some View {
        let big = size.isAccessibilitySize
        HStack(spacing:10) {
            if busy { ProgressView().tint(nil) } else if let symbol = symbol, !(big && tight == .word) {
                // Symbols differ in height, and buttons beside each other must not.
                if big && tight == .symbol { Image(systemName:symbol).font(.system(size:38,weight:.semibold)).frame(height:52).accessibilityHidden(true) }
                else { Image(systemName:symbol).accessibilityHidden(true) }
            }
            if !(big && tight == .symbol) { Text(title).lineLimit(tight == .roomy ? 2 : 1).multilineTextAlignment(.center).minimumScaleFactor(0.5) }
        }
        .font(.title3.weight(.semibold))
    }
}

struct BigStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var kind = BigButton.Kind.main, side: CGFloat? = nil
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal,side == nil ? 14 : 4)
            .padding(.vertical,10)
            .frame(maxWidth:side ?? .infinity,minHeight:Metrics.button)
            .foregroundStyle(kind == .plain ? Theme.accent : .white)
            .background(kind == .main ? Theme.fill : kind == .plain ? Theme.quiet : Theme.nightButton,in:RoundedRectangle(cornerRadius:Metrics.button/2,style:.continuous))
            .contentShape(RoundedRectangle(cornerRadius:Metrics.button/2,style:.continuous))
            .opacity(!enabled ? 0.45 : configuration.isPressed ? 0.7 : 1)
            .hoverEffect(.highlight)
    }
}

// What a screen can do is always here, at the bottom and large, in reach of the
// thumb that holds the phone. The title bar stays empty.
struct BottomBar<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var size
    let fades: Bool, content: Content
    init(fades: Bool = true,@ViewBuilder _ content: () -> Content) { self.fades = fades; self.content = content() }
    var body: some View {
        // Beside each other while the words fit.
        Group { if size.isAccessibilitySize { VStack(spacing:10) { content } } else { HStack(spacing:12) { content } } }
            .padding(.horizontal,Metrics.gap)
            .column()
            .padding(.vertical,12)
            .background { Theme.paper.ignoresSafeArea() }
            .fade(Theme.paper,shown:fades)
    }
}

struct Hairline: View { var body: some View { Rectangle().fill(Theme.hairline).frame(height:1).accessibilityHidden(true) } }

// What a page waits for, with the turning sign in front.
struct WorkingLabel: View {
    let text: String, alignment: Alignment
    init(_ text: String,alignment: Alignment = .leading) { self.text = text; self.alignment = alignment }
    var body: some View {
        HStack(spacing:12) {
            ProgressView()
            Text(text).font(.title3).foregroundStyle(Theme.soft).fixedSize(horizontal:false,vertical:true)
        }
        .frame(maxWidth:.infinity,alignment:alignment)
        .accessibilityElement(children:.combine)
    }
}

extension View {
    // For the keyboard of an iPad: Escape on Done, Cancel, Back and the safe answer of a question, Return on the one button
    // that goes on. Never behind the cover. The Mac has its own keys, see Mac/Desk.swift.
    func padKey(_ shortcut: KeyboardShortcut,when wanted: Bool = true) -> some View { modifier(PadKey(shortcut:shortcut,wanted:wanted)) }
}
private struct PadKey: ViewModifier {
    @Environment(AppModel.self) private var model
    let shortcut: KeyboardShortcut, wanted: Bool
    func body(content: Content) -> some View { content.keyboardShortcut(Device.isPad && wanted && !model.showsCover ? shortcut : nil) }
}

// A warning in the normal text color.
struct ProblemLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Label { Text(text).fixedSize(horizontal:false,vertical:true) } icon: { Image(systemName:"exclamationmark.triangle.fill") }
            .font(.body.weight(.medium))
            .foregroundStyle(Theme.ink)
            .frame(maxWidth:.infinity,alignment:.leading)
            .padding(14)
            .background(Theme.quiet,in:RoundedRectangle(cornerRadius:Metrics.corner,style:.continuous))
            .accessibilityElement(children:.combine)
    }
}

extension View {
    // The safe answer is the strong button.
    func question(_ title: String,_ text: String,shown: Binding<Bool>,stay: String,go: String,_ action: @escaping () -> Void) -> some View {
        overlay {
            if shown.wrappedValue {
                Panel(title:title,text:text) {
                    BigButton(go,kind:.plain) { shown.wrappedValue = false; action() }
                    BigButton(stay) { shown.wrappedValue = false }.padKey(.cancelAction)
                }
            }
        }
    }
    // The banner and the one message. Only the view in front shows them:
    // below a sheet nobody would see them.
    func messages(when front: Bool) -> some View { modifier(Messages(front:front)) }
}

private struct Messages: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    let front: Bool
    func body(content: Content) -> some View {
        let notice = front ? model.notice : nil
        content
            .overlay(alignment:.top) {
                if front, let banner = model.banner {
                    Text(banner.text)
                        .font(.body.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Theme.paper)
                        .padding(.horizontal,20).padding(.vertical,14)
                        .background(Theme.ink,in:RoundedRectangle(cornerRadius:Metrics.corner,style:.continuous))
                        .padding(.horizontal,Metrics.gap)
                        .column()
                        .allowsHitTesting(false)
                        .transition(still ? .opacity : .move(edge:.top).combined(with:.opacity))
                        .id(banner.id)
                        .accessibilityHidden(true)      // read aloud below instead
                }
            }
            .animation(.easeOut(duration:0.2),value:model.banner)
            .onChange(of:model.banner) { _,banner in
                if front, let banner = banner { AccessibilityNotification.Announcement(banner.text).post() }
            }
            .overlay {
                if let notice = notice {
                    Panel(title:notice.title,text:notice.text) {
                        if notice.opensSettings { BigButton("Open Settings",symbol:"gear",kind:.plain) { model.notice = nil; model.openSettings() } }
                        BigButton("OK") { model.notice = nil }
                    }
                }
            }
    }
}

private enum PanelWidth { static let usual: CGFloat = 480, most: CGFloat = 760 }

// A question or a message over the page. The system's alert has small buttons, and these are as
// large as everywhere else and at the same place.
struct Panel<Buttons: View>: View {
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var size
    @ScaledMetric(relativeTo:.title3) private var grown: CGFloat = PanelWidth.usual        // on an iPad it grows with the letters
    let title: String, text: String, buttons: Buttons
    init(title: String,text: String,@ViewBuilder _ buttons: () -> Buttons) { self.title = title; self.text = text; self.buttons = buttons() }
    var body: some View {
        let wide = width == .regular
        ZStack(alignment:wide ? .center : .bottom) {
            Color.black.opacity(0.5).ignoresSafeArea().accessibilityHidden(true)
            VStack(spacing:0) {
                ViewThatFits(in:.vertical) { words; LongWords(words:words) }
                Group { if size.isAccessibilitySize { VStack(spacing:10) { buttons } } else { HStack(spacing:12) { buttons } } }
                    .padding(.horizontal,Metrics.gap).padding(.bottom,wide ? Metrics.gap : 12)
            }
            .frame(maxWidth:wide ? min(max(grown,PanelWidth.usual),PanelWidth.most) : .infinity)
            .background {
                // At the bottom of the phone it goes on to the edge of the screen.
                UnevenRoundedRectangle(topLeadingRadius:30,bottomLeadingRadius:wide ? 30 : 0,bottomTrailingRadius:wide ? 30 : 0,topTrailingRadius:30,style:.continuous)
                    .fill(Theme.panel).ignoresSafeArea(edges:wide ? [] : .bottom)
            }
            .padding(.horizontal,wide ? 24 : 0)
        }
        .accessibilityElement(children:.contain)
        .accessibilityAddTraits(.isModal)
        .onAppear { AccessibilityNotification.Announcement("\(title) \(text)").post() }
    }
    private var words: some View {
        VStack(alignment:.leading,spacing:10) {
            Text(title).font(.title.bold()).accessibilityAddTraits(.isHeader)
            Text(text).font(.title3).foregroundStyle(Theme.soft)
        }
        .foregroundStyle(Theme.ink)
        .fixedSize(horizontal:false,vertical:true)
        .frame(maxWidth:.infinity,alignment:.leading)
        .padding(.horizontal,22).padding(.vertical,24)
    }
}
// The words of a question that do not fit. Where they are cut can be an empty line, and then they would look complete: until
// the end is in view a line below them says that there is more. VoiceOver reads all of them anyway.
private struct LongWords<Words: View>: View {
    @State private var more = true
    let words: Words
    var body: some View {
        VStack(spacing:0) {
            // Clipped, or the words would go on above the edge of the panel.
            ScrollView { words }.clipped().overlay(alignment:.bottom) { Color.clear.frame(height:0).fade(Theme.panel,shown:more) }
                .onScrollGeometryChange(for:Bool.self) { $0.visibleRect.maxY < $0.contentSize.height-24 } action: { _,now in more = now }
            Label("More below",systemImage:"chevron.down").font(.body.weight(.semibold)).foregroundStyle(Theme.accent).lineLimit(1).minimumScaleFactor(0.5)
                .dynamicTypeSize(...DynamicTypeSize.accessibility2).padding(.top,2).padding(.bottom,10).opacity(more ? 1 : 0).accessibilityHidden(true)
        }
    }
}

// A picture that is ready to be drawn. Each view that shows one owns it and lets go of it
// when the app locks. The count is for the tests, which look for one that stayed.
@MainActor final class Decoded: Equatable {
    let image: UIImage
    private init(_ image: UIImage) {
        self.image = image
        #if DEBUG
        Self.alive += 1
        #endif
    }
    #if DEBUG
    nonisolated(unsafe) static var alive = 0
    deinit { MainActor.assumeIsolated { Self.alive -= 1 } }
    #endif
    convenience init(cut: CGImage) { self.init(UIImage(cgImage:cut)) }
    nonisolated static func == (a: Decoded,b: Decoded) -> Bool { a === b }
    static func make(_ data: Data,longest: Int) async throws -> Decoded {
        let image = try await Task.detached(priority:.userInitiated) { UIImage(cgImage:try PictureEdit.upright(data,longest:longest)) }.value
        try Task.checkCancellation()
        return Decoded(image)
    }
}
