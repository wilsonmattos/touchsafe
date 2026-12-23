import SwiftUI

// The list on one side and the open item on the other. Everything that asks or is filled in lies over both,
// in this same window, so that one cover hides all of it.
struct DeskView: View {
    @Environment(AppModel.self) private var model
    @Environment(Desk.self) private var desk
    @State private var room: CGFloat = 1120
    var body: some View {
        let front = desk.front
        HStack(spacing:0) {
            if !bare {
                SideList().frame(width:min(380,max(300,room*0.32)))
                Rectangle().fill(Theme.hairline).frame(width:1)
            }
            page.frame(maxWidth:.infinity,maxHeight:.infinity)
                .overlay { if case .item(let id) = desk.target, id == desk.current?.id { DropFrame("Add it to \(desk.current?.shownTitle ?? "this")") } }
                .onGeometryChange(for:CGRect.self) { $0.frame(in:.global) } action: { desk.page = $0 }
        }
        .overlay { if desk.target == .new { DropFrame("Add something new with it") } }
        .paper()
        .onGeometryChange(for:CGFloat.self) { $0.size.width } action: { room = $0 }
        .disabled(front != .nothing).accessibilityHidden(front != .nothing)
        .overlay { if model.opensFile { OpeningFileView() } }       // between the unlock and the page of a file that opened the app
        .overlay { if let form = model.form { Card(wide:form.picksKind ? 560 : form.cutting != nil || form.checking != nil ? 760 : 860,high:form.picksKind ? 600 : 820) { DeskForm(form:form) } } }
        .cloudPages(when:!model.settings)
        .overlay { if model.settings { Card(wide:560) { SettingsView() } } }
        .overlay { if model.people.page != nil, model.people.page != .people { Card(wide:600,high:820) { PeoplePages() } } }
        .overlay { if let viewing = model.viewing { DeskViewer(viewing:viewing) } }
        .overlay { if let file = model.opened { DeskFileViewer(file:file).id(file.url) } }
        .sharing(when:true)
        .overlay { if case .sheet(let packet) = model.sharing { ShareWays(packet:packet).id(model.shareRequest) } }          // each request opens a menu of its own
        .onChange(of:SharedPage(model)) { desk.pictureLeft() }          // the menu of a picture closes with the page it was opened on
        .overlay { if case .file(let file) = model.sharing { FileShareWays(file:file).id(file.url) } }
        .trashQuestions(when:desk.leaving == nil)
        .overlay { if let what = desk.leaving { Leaving(what:what) } }
        .messages(when:!model.showsCover)
        .foregroundStyle(Theme.ink)
    }
    @ViewBuilder private var page: some View {
        if let id = model.path.last, id == AppModel.trashPage || id == AppModel.choosePage || model.item(id) != nil {
            Group {
                if id == AppModel.choosePage { ChoiceView(id:model.path.first ?? id) }
                else if id == AppModel.trashPage || model.path.first == AppModel.trashPage && model.item(id) == nil { TrashView() }
                else if let thing = model.bin.trash[id] { ThrownView(thing:thing) }
                else if let item = model.item(id), item.newer { NewerPage(item:item) } else { PageView(id:id) }
            }
            .id(id)
        } else if model.isOpen, !model.items.isEmpty {
            VStack(spacing:18) {
                AppMark(size:88)
                Text("Type to search. A comma or Return keeps a word and starts another. Return on an empty field opens the first one.").font(.title3).foregroundStyle(Theme.soft).multilineTextAlignment(.center)
            }
            .padding(24)
        } else if bare { empty } else { Color.clear }
    }
    // Nothing to list, and nothing to put back.
    private var bare: Bool { model.isOpen && model.items.isEmpty && model.bin.trash.isEmpty }
    private var empty: some View {
        VStack(spacing:0) {
            HStack { Spacer(); TopButton("Settings",symbol:"gearshape") { model.settings = true } }.padding(.horizontal,Metrics.gap).padding(.top,8)
            Spacer()
            VStack(spacing:14) {
                AppMark(size:88)
                Text("Nothing here yet").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader).padding(.top,6)
                Text("Add your first item, or drop a picture of it onto this window.").font(.title3).foregroundStyle(Theme.soft).multilineTextAlignment(.center)
                BigButton("Add",symbol:"plus") { model.add(nil) }.frame(maxWidth:260).padding(.top,8)
            }
            .frame(maxWidth:440).padding(24)
            Spacer(); Spacer()
        }
    }
}

// Where a dragged picture lands, in words and as a frame.
struct DropFrame: View {
    let words: String
    init(_ words: String) { self.words = words }
    var body: some View {
        let shape = RoundedRectangle(cornerRadius:Metrics.corner,style:.continuous)
        shape.fill(Theme.paper.opacity(0.82)).overlay(shape.strokeBorder(Theme.accent,lineWidth:3))
            .overlay { Label(words,systemImage:"photo.badge.plus").font(.title2.weight(.semibold)).foregroundStyle(Theme.accent).multilineTextAlignment(.center).padding(24) }
            .padding(10).allowsHitTesting(false)
    }
}

// Something that is filled in: over the list and the page, and as high as the window allows.
struct Card<Content: View>: View {
    let wide: CGFloat
    var high: CGFloat = 820
    @ViewBuilder let content: Content
    var body: some View {
        ZStack {
            Color.black.opacity(0.45).accessibilityHidden(true).contentShape(Rectangle()).onTapGesture {}
            content.environment(\.isInCard,true)
                .frame(maxWidth:wide*min(TextSize.now.by,1.35),maxHeight:high*min(TextSize.now.by,1.35))
                .background(Theme.paper).clipShape(RoundedRectangle(cornerRadius:22,style:.continuous))
                .shadow(color:.black.opacity(0.3),radius:24,y:8)
                .padding(.horizontal,32).padding(.vertical,34)
        }
        .accessibilityElement(children:.contain).accessibilityAddTraits(.isModal)
    }
}

private struct Leaving: View {
    @Environment(AppModel.self) private var model
    @Environment(Desk.self) private var desk
    let what: Desk.Leaving
    var body: some View {
        let new = model.form?.isNew == true
        Panel(title:what == .app ? "Quit without saving?" : new ? "Discard what you typed?" : "Discard your changes?",text:"Nothing has been saved yet.") {
            BigButton(what == .app ? "Quit" : "Discard",kind:.plain) { desk.leave() }
            BigButton("Keep Editing") { desk.leaving = nil }
        }
    }
}
