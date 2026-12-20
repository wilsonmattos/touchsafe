import SwiftUI

// What was read from the pictures, each value right under its own strip of the picture. One touch
// confirms all that was in view, so the button comes only after the last line has been on the screen.
struct CheckView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    @Bindable var form: CardForm
    let change: (Spot) -> Void
    @State private var strips: [Spot:Decoded] = [:]
    @State private var place = ScrollPosition(edge:.top)
    // On the screen: where the lines begin and end, and between what they can be seen.
    @State private var lines = CGRect.zero
    @State private var top: CGFloat = 0
    @State private var bar: CGFloat = 0
    private var atEnd: Bool { bar > 0 && lines.height > 0 && lines.maxY <= bar+4 }
    @State private var ready = false
    private var spots: [Spot] { Spot.read.filter { form.unchecked.contains($0) } }
    private var saves: Bool { form.checking == .save }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:0) {
                Text("Is this right?").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader).padding(.top,20)
                Text("Compare each line with the picture above it.").font(.body).foregroundStyle(Theme.soft).padding(.top,2).padding(.bottom,12)
                VStack(spacing:0) {
                    ForEach(spots,id:\.self) { spot in
                        if spot != spots.first { Hairline().padding(.leading,16) }
                        row(spot)
                    }
                }
                .slab()
            }
            .foregroundStyle(Theme.ink)
            .onGeometryChange(for:CGRect.self) { $0.frame(in:.global) } action: { lines = $0 }
            .padding(.horizontal,Metrics.gap).padding(.bottom,Metrics.gap)
            .column()
        }
        .scrollPosition($place)
        .onGeometryChange(for:CGFloat.self) { $0.frame(in:.global).minY } action: { top = $0 }
        .paper()
        .safeAreaInset(edge:.bottom,spacing:0) {
            BottomBar {
                BigButton("Back",kind:.plain) { form.checking = nil }
                if atEnd {
                    BigButton(saves ? "Yes, Save" : "Yes",symbol:"checkmark",busy:form.isLooking) { if ready { let seen = Set(spots); Task { await model.confirm(seen,in:form) } } }
                } else { BigButton("More",symbol:"arrow.down") { if ready { withAnimation { place.scrollTo(y:top-lines.minY+(bar-top)*0.8) } } } }
            }
            .onGeometryChange(for:CGFloat.self) { $0.frame(in:.global).minY } action: { bar = $0 }
        }
        // A second touch by a trembling hand must not answer a question that nobody has read yet.
        .task(id:[atEnd ? 1 : 0,spots.count]) {
            ready = false
            try? await Task.sleep(for:.seconds(0.8))
            if !Task.isCancelled { ready = true }
        }
        .task(id:spots) { strips = await model.strips(spots,in:form).mapValues(Decoded.init(cut:)) }
        .accessibilityElement(children:.contain)
        .accessibilityAddTraits(.isModal)
        .onAppear { AccessibilityNotification.ScreenChanged().post() }
    }
    private func row(_ spot: Spot) -> some View {
        let big = size.isAccessibilitySize, layout = big ? AnyLayout(VStackLayout(alignment:.leading,spacing:6)) : AnyLayout(HStackLayout(spacing:10))
        return layout {
            VStack(alignment:.leading,spacing:big ? 6 : 4) {
                Group {
                    // Nobody can compare a barcode, so it says where the value is from. Its text is corrected by the code itself.
                    if form.item.kind == .license, form.place(spot)?.origin == .machine { Text("From the barcode on the back").font(.subheadline.weight(.medium)).foregroundStyle(Theme.accent).fixedSize(horizontal:false,vertical:true) }
                    else if let strip = strips[spot] { Image(uiImage:strip.image).resizable().scaledToFit().frame(maxHeight:Self.height(strip.image.size,big),alignment:.leading).clipShape(RoundedRectangle(cornerRadius:8,style:.continuous)) }
                    else { Color.clear.frame(height:36) }
                }
                Text(form.title(spot)).font(.subheadline).foregroundStyle(Theme.soft)
                value(spot).padding(.top,big ? -4 : -3)
            }
            .frame(maxWidth:.infinity,alignment:.leading)
            .accessibilityElement(children:.ignore)
            .accessibilityLabel("\(form.title(spot)), check this")
            .accessibilityValue(spoken(spot))
            Button { change(spot) } label: { Pill("Change") }
                .buttonStyle(.plain).accessibilityLabel("Change \(form.title(spot))")
        }
        .padding(.horizontal,16).padding(.vertical,8)
    }
    // Two lines of print get more room than one.
    private static func height(_ size: CGSize,_ big: Bool) -> CGFloat { size.height > size.width*0.3 ? (big ? 200 : 76) : big ? 110 : 40 }
    private func isNumber(_ spot: Spot) -> Bool { spot == .field(.number) || spot == .field(.code) || spot == .field(.code2) }
    private func spoken(_ spot: Spot) -> String { isNumber(spot) ? CardWords.spoken(form.value(spot)) : form.value(spot) }
    @ViewBuilder private func value(_ spot: Spot) -> some View {
        let text = form.value(spot)
        if spot == .field(.number) && form.item.kind == .card && size.isAccessibilitySize {
            VStack(alignment:.leading,spacing:0) { ForEach(Array(CardWords.rows(text,most:9).enumerated()),id:\.offset) { Text($1).font(.system(size:46,weight:.medium,design:.monospaced)).lineLimit(1).fixedSize() } }
        } else if isNumber(spot) { Text(text).font(.system(.title3,design:.monospaced).weight(.medium)).lineLimit(size.isAccessibilitySize ? 2 : 1).minimumScaleFactor(0.6) }
        else if [.field(.expires),.field(.born),.field(.issued)].contains(spot) { Text(text).wholeDate().font(.title3.weight(.medium)) }
        else { Text(text).font(.title3.weight(.medium)).fixedSize(horizontal:false,vertical:true) }
    }
}

// Save was touched before the pictures were read. It goes on by itself, unless somebody does not want to wait.
struct StillReading: View {
    @Environment(AppModel.self) private var model
    let form: CardForm
    @State private var ready = false            // not for the second touch of a trembling hand
    var body: some View {
        Panel(title:"Still reading the picture",text:"You can check and save it right after that.") {
            BigButton("Save Now",kind:.plain) { if ready { Task { await model.saveUnread(form) } } }
            BigButton("Back") { if ready { form.waitsToSave = false } }
        }
        .task { try? await Task.sleep(for:.seconds(0.8)); ready = true }
    }
}

// A button that shares its row with what it belongs to.
private struct Pill: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.body.weight(.semibold)).foregroundStyle(Theme.accent).lineLimit(1).padding(.horizontal,14).frame(minWidth:84,minHeight:Metrics.target)
            .background(Theme.quiet,in:Capsule()).contentShape(Capsule())
    }
}

// At a value that was read and that nobody has compared yet.
struct CheckMark: View {
    var body: some View {
        Label("Check this",systemImage:"eye.fill").labelStyle(.titleAndIcon).lineLimit(1).fixedSize()
            .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.late)
            .padding(.leading,8).padding(.trailing,10).padding(.vertical,2)
            .background(Theme.lateBack,in:Capsule())
            .accessibilityHidden(true)          // the name of the field says it
    }
}

// At the top of the form: what the reading of the pictures is doing, or what it gave.
struct ReadingState: View {
    @Environment(AppModel.self) private var model
    let form: CardForm
    private enum State: Equatable { case nothing, looking, found(Int), empty, unread, misfit }
    private var state: State {
        if form.isLooking { return .looking }
        if !form.unchecked.isEmpty { return .found(form.unchecked.count) }
        return form.sawMisfit ? .misfit : form.foundNothing ? .empty : form.mayRead ? .unread : .nothing
    }
    var body: some View {
        let state = state
        Group {
            switch state {
            case .nothing: EmptyView()
            case .looking: HStack(spacing:12) { ProgressView(); words("Reading the picture. You can go on.") }.frame(minHeight:Metrics.target)
            case .found(let count):
                VStack(alignment:.leading,spacing:10) {
                    if form.sawMisfit { words(Self.doubt) }
                    words(count == 1 ? "1 value was read from the picture. It is saved once you have checked it." : "\(count) values were read from the pictures. They are saved once you have checked them.")
                    BigButton(count == 1 ? "Check 1 Value" : "Check \(count) Values",symbol:"eye",kind:.plain) { form.checking = .look }
                }
            case .misfit: words(Self.doubt)
            case .empty: words("Nothing could be read from the pictures. You can type the details.")
            case .unread: BigButton("Read the Pictures",symbol:"text.viewfinder",kind:.plain) { model.readPictures(form) }
            }
        }
        .padding(state == .nothing ? 0 : 16)
        .frame(maxWidth:.infinity,alignment:.leading)
        .background { if state != .nothing { RoundedRectangle(cornerRadius:Metrics.corner,style:.continuous).fill(Theme.raised) } }
        .padding(.top,state == .nothing ? 0 : 12)
        .onChange(of:state) { _,now in
            switch now {
            case .found(let count): say("\(count) \(count == 1 ? "value" : "values") to check")
            case .misfit: say(Self.doubt)
            case .empty: say("Nothing could be read from the pictures")
            case .looking: say("Reading the picture")
            default: break
            }
        }
    }
    private static let doubt = "A number was seen, but its digits do not fit together. Please type it yourself."
    private func words(_ text: String) -> some View { Text(text).font(.body).foregroundStyle(Theme.ink).fixedSize(horizontal:false,vertical:true) }
    private func say(_ text: String) { AccessibilityNotification.Announcement(text).post() }
}
