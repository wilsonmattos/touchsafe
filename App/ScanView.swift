import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// The camera asks for one side after the other. The words stand on solid ground above the
// picture and never over it, and everything that is touched is as large as a thumb.
struct ScanView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    let form: CardForm, scan: Scan
    @State private var chosen: PhotosPickerItem?
    @State private var choosing = false
    @State private var told = ""
    @ScaledMetric(relativeTo:.largeTitle) private var headline: CGFloat = Device.isPad ? 50 : 40
    @ScaledMetric(relativeTo:.title2) private var help: CGFloat = Device.isPad ? 28 : 22
    static let tall: CGFloat = 76           // the smallest height of what is touched here
    var body: some View {
        // One camera view for both ways to hold an iPad: a second one would tell the scan a size that is no longer true.
        ScanLayout { words; picture; buttons }
            .padding(.horizontal,Device.isPad ? 24 : Metrics.gap).padding(.top,14).padding(.bottom,12)
        .foregroundStyle(Theme.ink)
        .paper()
        .messages(when:form.cutting == nil && !model.showsCover)
        .fullScreenCover(isPresented:Binding(get:{ form.cutting != nil },set:{ if !$0 { form.cutting = nil } })) { CutView(form:form).tint(Theme.accent) }
        .onChange(of:form.cutting == nil) { _,closed in if closed { model.cutEnded(form) } }
        .onChange(of:scan.uncut != nil,initial:true) { _,found in if found { model.cutScan(form) } }
        .fileImporter(isPresented:$choosing,allowedContentTypes:[.image]) { answer in
            guard case .success(let file) = answer else { return }
            load { try Incoming.file(file) }
        }
        .onChange(of:chosen) { _,item in
            guard let item = item else { return }
            chosen = nil
            load { try await Incoming.library(item) }
        }
        // The moment itself: a light touch, and the word for it.
        .sensoryFeedback(.impact(weight:.medium),trigger:scan.taken) { old,new in new > old }
        .sensoryFeedback(.selection,trigger:scan.title)
        .onChange(of:scan.taken) { say("Picture taken.") }
        .onChange(of:scan.shape.upright) { _,now in say(now ? "The frame is upright." : "The frame is sideways.") }
        .onChange(of:spoken,initial:true) { _,now in say(now) }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }           // nobody touches the screen while aiming
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
    private func load(_ read: @escaping @Sendable () async throws -> Data) {
        Task { do { await model.chosen(try await read(),form,scan) } catch { form.problem = error.localizedDescription } }
    }
    // One after the other and never the same twice, or VoiceOver would talk without end.
    private var spoken: String { title+". "+line }
    private func say(_ text: String) {
        guard told != text else { return }
        told = text
        var speech = AttributedString(text)
        speech.accessibilitySpeechAnnouncementPriority = .default
        AccessibilityNotification.Announcement(speech).post()
    }

    // Words
    private var title: String {
        if case .trouble(let trouble) = scan.phase { return trouble.title }
        return scan.title
    }
    private var line: String {
        if scan.making { return "Making the file." }
        switch scan.phase {
        case .trouble(let trouble): return trouble.text
        case .shown(_,let sharp):
            if scan.step.pages, scan.isFull { return "This file is full. Touch Done." }
            if scan.framed { return "No edges were found, so all of the frame was kept. Can you read everything?" }
            return sharp ? "Can you read everything?" : "It may not be sharp. Can you read everything?"
        case .taking: return "Taking the picture."
        default: return scan.words
        }
    }
    private var words: some View {
        VStack(alignment:.leading,spacing:6) {
            if let count = scan.count, !inTrouble { Steps(count:count,at:scan.at,of:scan.steps.count) }
            if let taken = scan.pagesTaken, !inTrouble { PagesTaken(words:taken,count:scan.kept.count) }
            Text(title).font(.system(size:min(headline,Device.isPad ? 80 : 60),weight:.bold)).minimumScaleFactor(0.6).lineLimit(2).accessibilityAddTraits(.isHeader).accessibilityIdentifier("scan title")
            // Two lines are always kept free, so the picture below does not jump with the words.
            ZStack(alignment:.topLeading) {
                Text("A\nB").hidden().accessibilityHidden(true)
                Text(line).foregroundStyle(scan.hint == .good && scan.turned && scan.phase == .aiming ? Theme.accent : Theme.soft).accessibilityIdentifier("scan hint")
            }
            .font(.system(size:help,weight:.semibold)).minimumScaleFactor(0.6).lineLimit(size.isAccessibilitySize ? 3 : nil)
            if let problem = form.problem { ProblemLabel(problem) }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)     // or no room is left for the picture
        .fixedSize(horizontal:false,vertical:true)
        .frame(maxWidth:.infinity,alignment:.leading)
        .transaction { $0.animation = nil }         // two lines fading into each other cannot be read
    }

    // The picture: what the camera sees, or the one that was taken
    @ViewBuilder private var picture: some View {
        ZStack {
            switch scan.phase {
            case .shown(let picture,_): TakenPicture(data:scan.ready?.best.jpeg ?? picture.jpeg,title:scan.step.title)
            case .trouble: TroubleSign()
            default: Finder(scan:scan)
            }
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .background(isLive ? Theme.night : Theme.raised)
        .clipShape(RoundedRectangle(cornerRadius:Metrics.corner,style:.continuous))
    }
    private var inTrouble: Bool { if case .trouble = scan.phase { return true } else { return false } }
    private var isLive: Bool { switch scan.phase { case .shown, .trouble: return false; default: return true } }

    // Buttons
    @ViewBuilder private var buttons: some View {
        VStack(spacing:12) {
            switch scan.phase {
            case _ where scan.making:
                HugeButton("Done",symbol:"checkmark",busy:true) {}
            case .shown where scan.step.pages:
                // Each page is said yes to by going on: with the next page, or with Done.
                if !scan.isFull { HugeButton("Add Page",symbol:"plus") { scan.addPage() } }
                row {
                    HugeButton("Take Again",symbol:"arrow.counterclockwise",kind:.plain,tight:.symbol) { scan.again() }
                    done(scan.isFull ? .main : .plain)
                }
            case .shown:
                HugeButton("Use This",symbol:"checkmark") { model.useScan(form) }
                HugeButton("Take Again",symbol:"arrow.counterclockwise",kind:.plain) { scan.again() }
            case .trouble(let trouble):
                if trouble == .refused { HugeButton("Open Settings",symbol:"gear") { model.openSettings() } }
                if trouble == .stopped { HugeButton("Try Again",symbol:"arrow.counterclockwise") { scan.again() } }
                row {
                    PhotosPicker(selection:$chosen,matching:.images) { BigLabel("Photos",symbol:"photo.on.rectangle",tight:.word).frame(minHeight:Self.tall-20) }
                        .buttonStyle(BigStyle(kind:.plain)).accessibilityLabel("Choose from Photos")
                    HugeButton("File",symbol:"folder",kind:.plain,tight:.word) { choosing = true }.accessibilityLabel("Choose a File")
                }
                row { leave; skip }
            default:
                // At the largest text four buttons do not fit in one row, so Turn Frame goes beside Take Picture.
                let high = size.isAccessibilitySize && scan.mayTurn
                row {
                    HugeButton("Take Picture",symbol:"camera",busy:scan.phase == .taking) { Task { await scan.take() } }
                    if high { turn.frame(maxWidth:110) }
                }
                row {
                    // Pages that were kept are never one touch from being thrown away: Done keeps them.
                    if scan.kept.isEmpty { leave } else { done(.plain) }
                    if scan.hasLight { HugeButton("Light",symbol:scan.lit ? "bolt.fill" : "bolt",kind:scan.lit ? .main : .plain,tight:.symbol) { scan.light() }.accessibilityAddTraits(scan.lit ? .isSelected : []) }
                    if scan.mayTurn, !high { turn }
                    skip
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
    }
    private var leave: some View { HugeButton("Cancel",kind:.plain,tight:.word) { model.endScan(form) } }
    private func done(_ kind: BigButton.Kind) -> some View { HugeButton("Done",symbol:"checkmark",kind:kind,tight:.word) { Task { await model.donePages(form) } } }
    // Turns the frame by hand, for a document whose edges are not seen. The symbol alone, as large as the others.
    private var turn: some View {
        HugeButton("Turn Frame",symbol:"rotate.right",kind:.plain,tight:.symbol,bare:true) { scan.turnFrame() }
            .accessibilityValue(scan.shape.upright ? "Upright" : "Sideways").accessibilityIdentifier("turn frame")
    }
    @ViewBuilder private var skip: some View { if let words = scan.step.skip { HugeButton(size.isAccessibilitySize ? "Skip" : words,kind:.plain,tight:.word) { model.skipScan(form) }.accessibilityLabel(words) } }
    private func row(@ViewBuilder _ content: () -> some View) -> some View { HStack(spacing:10) { content() } }
}

// The words above the picture and the buttons below it, or both beside it where there is room for that.
private struct ScanLayout: Layout {
    private func side(_ size: CGSize) -> CGFloat? { size.width > size.height && size.width > 700 ? min(420,size.width*0.36) : nil }
    func sizeThatFits(proposal: ProposedViewSize,subviews: Subviews,cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions(by:CGSize(width:390,height:700)) }
    func placeSubviews(in all: CGRect,proposal: ProposedViewSize,subviews: Subviews,cache: inout ()) {
        guard subviews.count == 3 else { return }
        let (words,picture,buttons) = (subviews[0],subviews[1],subviews[2])
        func put(_ view: LayoutSubview,_ r: CGRect) { view.place(at:r.origin,proposal:ProposedViewSize(r.size)) }
        func height(_ view: LayoutSubview,_ width: CGFloat) -> CGFloat { view.sizeThatFits(ProposedViewSize(width:width,height:nil)).height }
        if let side = side(all.size) {
            let x = all.maxX-side, low = height(buttons,side), high = height(words,side)
            put(picture,CGRect(x:all.minX,y:all.minY,width:all.width-side-24,height:all.height))
            put(words,CGRect(x:x,y:all.minY+max(0,(all.height-low-high)/2),width:side,height:high))
            put(buttons,CGRect(x:x,y:all.maxY-low,width:side,height:low))
        } else {
            let low = height(buttons,all.width), high = height(words,all.width)
            put(words,CGRect(x:all.minX,y:all.minY,width:all.width,height:high))
            put(picture,CGRect(x:all.minX,y:all.minY+high+14,width:all.width,height:max(80,all.height-high-low-28)))
            put(buttons,CGRect(x:all.minX,y:all.maxY-low,width:all.width,height:low))
        }
    }
}

// As BigButton, and a little larger: here one hand also holds the phone above the card.
private struct HugeButton: View {
    let title: String, symbol: String?, kind: BigButton.Kind, busy: Bool, tight: BigLabel.Tight, bare: Bool, action: () -> Void
    // bare: the symbol alone at every text size, for a button whose meaning the symbol carries and whose row is full.
    init(_ title: String,symbol: String? = nil,kind: BigButton.Kind = .main,busy: Bool = false,tight: BigLabel.Tight = .roomy,bare: Bool = false,action: @escaping () -> Void) {
        self.title = title; self.symbol = symbol; self.kind = kind; self.busy = busy; self.tight = tight; self.bare = bare; self.action = action
    }
    var body: some View {
        Button { if !busy { action() } } label: {
            Group {
                if bare, let symbol = symbol { Image(systemName:symbol).font(.system(size:26,weight:.semibold)).frame(minWidth:32) }
                else { BigLabel(title,symbol:symbol,busy:busy,tight:tight) }
            }
            .frame(minHeight:ScanView.tall-20)
        }
        .buttonStyle(BigStyle(kind:kind)).accessibilityLabel(title).accessibilityValue(busy ? "Working" : "")
    }
}

// Which side is being taken, and how many there are.
private struct Steps: View {
    let count: String, at: Int, of: Int
    var body: some View {
        HStack(spacing:10) {
            HStack(spacing:6) {
                ForEach(0..<of,id:\.self) { i in
                    RoundedRectangle(cornerRadius:4,style:.continuous).fill(i <= at ? Theme.accent : Theme.hairline).frame(width:30,height:19)
                        .overlay { if i < at { Image(systemName:"checkmark").font(.system(size:11,weight:.black)).foregroundStyle(Theme.paper) } }
                }
            }
            .accessibilityHidden(true)
            Text(count).font(.headline).foregroundStyle(Theme.soft)
        }
        .accessibilityElement(children:.combine)
    }
}

// What the camera sees, with the frame in the shape of the card.
private struct Finder: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    let scan: Scan
    var body: some View {
        GeometryReader { space in
            let window = scan.window(space.size), frame = window.frame, good = scan.hint == .good && scan.turned || scan.phase == .taking
            // Paper has square corners, a card round ones.
            let round = scan.shape.paper ? 10 : max(frame.width,frame.height)*0.038
            ZStack {
                if !model.showsCover, let camera = scan.camera { CameraPicture(camera:camera,size:space.size) }
                // Darker around the frame. It only shows the way: the card need not fill it exactly.
                FrameShape(frame:frame,round:round,around:true).fill(Color.black.opacity(0.35),style:FillStyle(eoFill:true))
                FrameShape(frame:frame,round:round).stroke(.white.opacity(0.95),style:StrokeStyle(lineWidth:good ? 8 : 4,dash:good ? [] : [26,14],dashPhase:13))
                if let quad = scan.card, scan.phase == .aiming, scan.turned {
                    Path { p in p.addLines(quad.corners.map(window.point)); p.closeSubpath() }.stroke(Theme.mint,style:StrokeStyle(lineWidth:6,lineJoin:.round))
                }
                if !scan.turned, !scan.step.pages { TurnSign(still:still) }
                if scan.phase == .taking { Color.white.opacity(0.25) }
            }
            // The frame turns to the document, slowly enough to be followed with the eyes.
            .animation(still ? nil : .spring(duration:0.45,bounce:0.1),value:scan.shape)
            .onChange(of:space.size,initial:true) { _,now in scan.placed(now) }
            .onChange(of:scan.at) { scan.placed(space.size) }
        }
        .accessibilityElement(children:.ignore).accessibilityLabel("Camera").accessibilityValue(scan.card == nil ? "No \(scan.step.thing) found" : "\(scan.step.thing.capitalized) found").accessibilityIdentifier("camera")
    }
}

// The frame, or everything around it, at a place that can move and turn.
private struct FrameShape: Shape {
    var frame: CGRect, round: CGFloat, around = false
    var animatableData: AnimatablePair<AnimatablePair<CGFloat,CGFloat>,AnimatablePair<CGFloat,CGFloat>> {
        get { AnimatablePair(AnimatablePair(frame.midX,frame.midY),AnimatablePair(frame.width,frame.height)) }
        set { frame = CGRect(x:newValue.first.first-newValue.second.first/2,y:newValue.first.second-newValue.second.second/2,width:newValue.second.first,height:newValue.second.second) }
    }
    func path(in rect: CGRect) -> Path {
        var path = Path()
        if around { path.addRect(rect) }
        path.addRoundedRect(in:frame,cornerSize:CGSize(width:round,height:round),style:.continuous)
        return path
    }
}

// How many pages the file has so far, as marks and in words.
private struct PagesTaken: View {
    let words: String, count: Int
    var body: some View {
        HStack(spacing:10) {
            HStack(spacing:-14) {
                ForEach(0..<min(count,5),id:\.self) { _ in
                    RoundedRectangle(cornerRadius:3,style:.continuous).fill(Theme.accent).frame(width:22,height:28)
                        .overlay(RoundedRectangle(cornerRadius:3,style:.continuous).stroke(Theme.paper,lineWidth:2))
                }
            }
            .accessibilityHidden(true)
            Text(words).font(.headline).foregroundStyle(Theme.soft).accessibilityIdentifier("pages taken")
        }
    }
}

// A card that turns over, for whoever reads pictures faster than words.
private struct TurnSign: View {
    let still: Bool
    private static let turn = 2.4           // seconds for one side and back
    var body: some View {
        TimelineView(.animation(paused:still)) { time in
            // It rests on each side for a moment, so both can be seen.
            let part = time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:Self.turn)/Self.turn
            let angle = still ? 180 : 180*(1-cos(min(1,max(0,part*1.6-0.3)) * .pi))/2
            ZStack {
                face(back:false).opacity(angle < 90 ? 1 : 0)
                face(back:true).rotation3DEffect(.degrees(180),axis:(0,1,0)).opacity(angle < 90 ? 0 : 1)
            }
            .rotation3DEffect(.degrees(angle),axis:(0,1,0),perspective:0.5)
        }
        .frame(width:132,height:84).padding(22)
        .background(Color.black.opacity(0.72),in:RoundedRectangle(cornerRadius:Metrics.corner,style:.continuous))
        .accessibilityHidden(true)
    }
    private func face(back: Bool) -> some View {
        RoundedRectangle(cornerRadius:9,style:.continuous).fill(.white).overlay(alignment:back ? .top : .leading) {
            if back { Rectangle().fill(Theme.strip).frame(height:18).padding(.top,12) }
            else { RoundedRectangle(cornerRadius:4).fill(Theme.goldDeep).frame(width:24,height:18).padding(.leading,14) }
        }
    }
}

private struct TroubleSign: View {
    var body: some View { Image(systemName:"camera").font(.system(size:72,weight:.light)).foregroundStyle(Theme.faint).overlay(Rectangle().fill(Theme.faint).frame(width:104,height:6).rotationEffect(.degrees(45))).accessibilityHidden(true) }
}

private struct TakenPicture: View {
    @Environment(AppModel.self) private var model
    let data: Data, title: String
    @State private var picture: Decoded?
    var body: some View {
        ZStack {
            if let picture = picture {
                Image(uiImage:picture.image).resizable().scaledToFit().clipShape(PictureShape(round:CardPicture.roundness(Int(picture.image.size.width),Int(picture.image.size.height)))).padding(12)
                    .accessibilityLabel("Picture of the \(title.lowercased())").accessibilityIdentifier("taken")
            } else { ProgressView().controlSize(.large) }
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .task(id:data) { if let next = try? await Decoded.make(data,longest:2000) { picture = next } }      // the cleaned one takes its place without a gap
    }
}

// The button of the form, and what can be taken again.
struct ScanButtons: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    let form: CardForm
    var body: some View {
        let missing = form.missingSteps, done = form.doneSteps
        VStack(spacing:10) {
            if !missing.isEmpty {
                BigButton(done.isEmpty ? form.item.kind.scanAll : missing[0].scan,symbol:"camera.viewfinder",kind:form.shots.isEmpty ? .main : .plain) { model.scan(form) }
            }
            if !done.isEmpty {
                let layout = size >= .xxLarge ? AnyLayout(VStackLayout(spacing:10)) : AnyLayout(HStackLayout(spacing:8))
                layout { ForEach(done,id:\.side) { step in BigButton(step.again,symbol:"camera",kind:.plain) { model.scan(form,again:step.side) } } }
            }
        }
        .disabled(form.saving)
    }
}
