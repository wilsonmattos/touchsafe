import AppKit
import SwiftUI

// The search is always ready: whatever is typed filters, Return opens the first, and the arrows go through the list.
struct SideList: View {
    @Environment(AppModel.self) private var model
    @Environment(Desk.self) private var desk
    var body: some View {
        @Bindable var desk = desk
        VStack(spacing:0) {
            HStack(spacing:8) {
                Spacer()                                // the three buttons of the window are here
                TopButton("Settings",symbol:"gearshape") { model.settings = true }.help("Settings (\u{2318},)")
                TopButton("Add",symbol:"plus") { desk.model.add(nil) }.help("Add (\u{2318}N)")
            }
            .padding(.top,8)
            if !model.items.isEmpty { search.padding(.top,10) }
            ScrollViewReader { page in
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:0) {
                        ForEach(Desk.groups,id:\.title) { group in
                            let found = desk.found(group.kinds)
                            if !found.isEmpty {
                                Text(group.title).sectionTitle()
                                ForEach(found) { row($0).id($0.id) }
                            }
                        }
                        if !desk.newer.isEmpty {
                            Text(ListView.newerGroup).sectionTitle()
                            ForEach(desk.newer) { NewerRow(item:$0,small:true).id($0.id) }
                        }
                        if !desk.search.isEmpty, desk.found.isEmpty, desk.newer.isEmpty { Text("Nothing found").font(.title3).foregroundStyle(Theme.soft).padding(16) }
                        if desk.search.isEmpty { TrashRow() }
                    }
                    .padding(.bottom,Metrics.gap)
                }
                .onChange(of:model.path) { if let id = model.path.last == AppModel.choosePage ? model.path.first : model.path.last { withAnimation(.easeOut(duration:0.15)) { page.scrollTo(id) } } }
            }
            CloudNote().padding(.bottom,12)         // always in view, however long the list is
            PutBackOffer().padding(.horizontal,-12)
        }
        .padding(.horizontal,12)
        .paper()
    }
    // The field, and under it the finished words. The cross takes off the pills and the text together.
    private var search: some View {
        @Bindable var desk = desk
        return VStack(alignment:.leading,spacing:8) {
            HStack(spacing:8) {
                Image(systemName:"magnifyingglass").font(.title3.weight(.medium)).accessibilityHidden(true)
                SearchField(text:$desk.query,size:15*TextSize.now.by)
                if !desk.search.isEmpty {
                    Button { desk.search.clear(); desk.find(selecting:false) } label: { Image(systemName:"xmark.circle.fill").font(.title3).foregroundStyle(Theme.soft).frame(width:32,height:Metrics.target).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityLabel("Clear search").help("Clear the search")
                }
            }
            .padding(.leading,14).padding(.trailing,6).frame(minHeight:Metrics.button)
            .background(Theme.raised,in:Capsule()).overlay(Capsule().strokeBorder(Theme.hairline,lineWidth:1))
            if !desk.search.pills.isEmpty { SearchPills(pills:desk.search.pills) { desk.search.removePill(at:$0); desk.find(selecting:false) }.padding(.horizontal,4) }
        }
    }
    // Also while its question is in front of it
    private func isOpen(_ item: Item) -> Bool { model.path.last == item.id || model.path.last == AppModel.choosePage && model.path.first == item.id }
    private func row(_ item: Item) -> some View {
        Button { model.path = [item.id] } label: { DeskRow(item:item) }
            .buttonStyle(DeskRowStyle(chosen:isOpen(item),target:desk.target == .item(item.id)))
            .accessibilityLabel(ListWords.spoken(item))
            .accessibilityAddTraits(isOpen(item) ? .isSelected : [])
            .contextMenu {
                if let field = [Field.number,.text].first(where:{ !item[$0].isEmpty }) { Button("Copy \(item.title(field))") { model.copy(field,of:item) } }
                Button("Edit") { model.path = [item.id]; model.edit(item.id) }
                Divider()
                Button("Delete") { model.path = [item.id]; model.askDelete(item) }
            }
            .onGeometryChange(for:CGRect.self) { $0.frame(in:.global) } action: { desk.rows[item.id] = $0 }
            .onDisappear { desk.rows[item.id] = nil }
    }
}

enum ListWords {
    static func spoken(_ item: Item) -> String { ListView.spoken(item) }
}

// Flat on the ground and not in a white group: at this size the lines between them would only be noise.
private struct DeskRow: View {
    @Environment(\.dynamicTypeSize) private var size
    let item: Item
    var body: some View {
        HStack(spacing:14) {
            if !size.isAccessibilitySize { Picture(item.guardsPictures ? nil : item.front,Previews.row) { Likeness(item).lying(0.5) }.frame(width:62,height:44) }
            VStack(alignment:.leading,spacing:3) {
                Text(item.shownTitle).font(.body.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2).multilineTextAlignment(.leading)
                details
                if item.question != nil { QuestionSign() }
            }
            .frame(maxWidth:.infinity,alignment:.leading)
        }
        .padding(.horizontal,12).padding(.vertical,8).frame(minHeight:Metrics.row)
    }
    @ViewBuilder private var details: some View {
        if item.hasExpired { Late(date:item[.expires]) }
        else if let ending = item.ending { CoveredNumber(groups:1,ending:ending,size:14*TextSize.now.by) }
        else if item.kind == .note, !item.title.isEmpty { Text("Notes & files").font(.subheadline).foregroundStyle(Theme.soft) }
        else if !item[.expires].isEmpty { Text("Expires \(item[.expires])").font(.subheadline).monospacedDigit().foregroundStyle(Theme.soft) }
    }
}
private struct DeskRowStyle: ButtonStyle {
    let chosen: Bool, target: Bool
    func makeBody(configuration: Configuration) -> some View { Look(style:self,configuration:configuration) }
    private struct Look: View {
        @State private var over = false
        let style: DeskRowStyle, configuration: Configuration
        var body: some View {
            let shape = RoundedRectangle(cornerRadius:14,style:.continuous)
            configuration.label
                .contentShape(shape)
                .background { if style.chosen || style.target || configuration.isPressed { shape.fill(Theme.quiet) } else if over { shape.fill(Theme.raised) } }
                .overlay { if style.target { shape.strokeBorder(Theme.accent,lineWidth:3) } }
                .onHover { over = $0 }
        }
    }
}

// A field of AppKit, because SwiftUI's does not say where the cursor is and cannot be reached by the window's keys.
private struct SearchField: NSViewRepresentable {
    @Environment(Desk.self) private var desk
    @Binding var text: String
    let size: CGFloat
    func makeCoordinator() -> Listener { Listener(self) }
    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        field.isBordered = false; field.drawsBackground = false; field.focusRingType = .none
        field.cell?.isScrollable = true; field.cell?.wraps = false; field.lineBreakMode = .byTruncatingTail
        field.isAutomaticTextCompletionEnabled = false
        field.delegate = context.coordinator
        field.setAccessibilityLabel("Search")
        field.setContentHuggingPriority(.defaultLow,for:.horizontal)
        field.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        desk.searchField = field
        return field
    }
    func updateNSView(_ field: NSTextField,context: Context) {
        context.coordinator.owner = self
        if field.stringValue != text { field.stringValue = text }
        if field.font?.pointSize != size {
            field.font = .systemFont(ofSize:size)
            field.placeholderAttributedString = NSAttributedString(string:"Search",attributes:[.font:NSFont.systemFont(ofSize:size),.foregroundColor:NSColor(Theme.soft)])
        }
        field.textColor = NSColor(Theme.ink)
    }
    final class Listener: NSObject, NSTextFieldDelegate {
        var owner: SearchField
        init(_ owner: SearchField) { self.owner = owner }
        func controlTextDidChange(_ note: Notification) { if let field = note.object as? NSTextField { owner.text = field.stringValue } }
    }
}
