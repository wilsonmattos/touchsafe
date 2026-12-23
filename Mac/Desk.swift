import AppKit
import Observation
import SwiftUI

// What only a desk has: what was typed into the search, the keys, and where a dragged picture lands.
// Everything about the items themselves is in AppModel, the same one as on the iPhone.
@MainActor @Observable final class Desk {
    let model: AppModel
    var search = Search()                      // the pills, and the text still being typed
    var query: String { get { search.text } set { search.text = newValue } }
    var leaving: Leaving?                       // the question before typed work is dropped
    var target: Target?                         // what a dragged picture is over
    enum Leaving { case form, app }
    enum Target: Equatable { case item(UUID), form, new }
    @ObservationIgnored var rows: [UUID:CGRect] = [:]       // where the items of the list are, in the window, from its top
    @ObservationIgnored var page = CGRect.zero              // where the open item is
    @ObservationIgnored weak var searchField: NSTextField?
    @ObservationIgnored weak var window: NSWindow?
    @ObservationIgnored weak var openPanel: NSSavePanel?
    @ObservationIgnored private(set) lazy var asks = CameraAsks(self)       // the pictures that a nearby iPhone was asked for
    @ObservationIgnored var dropped: Notice?                // about one that came too late, until it can be said
    @ObservationIgnored var picture: ObjectIdentifier?      // the one that was last given to the share menu, see Desk.share
    @ObservationIgnored var quit: () -> Void = {}
    @ObservationIgnored private var waiting: (form: UUID,arriving: Arriving)?      // a picture or file for a new item, until it is known what the item is
    init(_ model: AppModel) { self.model = model; model.fileErased = { FileSave.erased($0); SendOut.erased($0) }; model.locked = { [weak self] in self?.locked() }; _ = asks }

    // The list, as it is shown: in three groups, and only what fits the search.
    static let groups = Kind.listGroups
    func found(_ kinds: [Kind]) -> [Item] { search.find(model.items.filter { kinds.contains($0.kind) && !$0.newer }) }
    var newer: [Item] { search.find(model.items.filter(\.newer)) }      // shown last and never opened, see NewerRow
    var found: [Item] { Self.groups.flatMap { found($0.kinds) } }
    var current: Item? { model.path.last.flatMap { id in model.items.first { $0.id == id } } }

    // What is in front of the list and the page. Nothing behind it gets a key or a click.
    enum Front { case nothing, cover, notice, opening, question, sharing, people, viewer, cloud, settings, form }
    var front: Front { model.showsCover ? .cover : behindCover }
    var behindCover: Front {
        if model.notice != nil { return .notice }
        if model.opensFile { return .opening }          // "Opening the file securely…": no key reaches the list behind it
        if leaving != nil || model.bin.question != nil || model.desk.question != nil { return .question }
        if model.sharing != nil { return .sharing }
        if model.people.page != nil, model.people.page != .people { return .people }      // Share, a card or a share that came
        if model.viewing != nil || model.opened != nil { return .viewer }
        if model.desk.page != nil { return .cloud }
        if model.settings { return .settings }
        return model.form == nil ? .nothing : .form
    }

    // Keys. True when the key is used up.
    func key(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, event.modifierFlags.isDisjoint(with:[.command,.control]) else { return false }
        let writes = window?.firstResponder is NSTextView, searches = writes && searchField?.currentEditor() === window?.firstResponder
        switch event.keyCode {
        case 53: return escape()
        case 36, 76:
            switch front {
            // Return in the search makes a pill of what is typed. With nothing typed it opens the first one.
            case .nothing where !writes || searches: return searches && search.endText() || openFirst()
            case .notice: model.notice = nil; return true
            case .question: stay(); return true
            case .cover where model.showsLock && !model.asksBackupPassword && !(model.offersPin && model.pin.entry): Task { await model.takeStep() }; return true
            default: return false
            }
        // Delete in an empty search takes the last pill off, like its cross.
        case 51 where front == .nothing && searches && search.text.isEmpty && !search.pills.isEmpty: search.removeLastPill(); return true
        case 125 where front == .nothing && (!writes || searches): step(1); return true
        case 126 where front == .nothing && (!writes || searches): step(-1); return true
        case 123 where front == .viewer: turnPage(-1); return true
        case 124 where front == .viewer: turnPage(1); return true
        default: break
        }
        // Whatever is typed anywhere goes into the search.
        guard front == .nothing, !writes, model.path.first != AppModel.trashPage, let text = event.characters, let first = text.unicodeScalars.first,
              !CharacterSet.controlCharacters.contains(first), !(0xF700...0xF8FF).contains(first.value) else { return false }
        if text == " " && query.isEmpty { return false }
        find(selecting:false)
        guard let editor = searchField?.currentEditor() as? NSTextView else { return false }
        editor.insertText(text,replacementRange:editor.selectedRange())
        return true
    }
    func find(selecting: Bool = true) {
        guard front == .nothing, let field = searchField, let window = window else { return }
        if field.currentEditor() == nil { window.makeFirstResponder(field) }
        if let editor = field.currentEditor() { editor.selectedRange = selecting ? NSRange(location:0,length:editor.string.utf16.count) : NSRange(location:editor.string.utf16.count,length:0) }
    }
    @discardableResult func openFirst() -> Bool {
        guard let first = found.first else { return false }
        if search.isEmpty, current != nil { return true }        // it would jump away from what is open
        model.path = [first.id]
        return true
    }
    func step(_ by: Int) {
        let list = found
        guard !list.isEmpty else { return }
        let next = current.flatMap { now in list.firstIndex { $0.id == now.id } }.map { $0+by } ?? (by > 0 ? 0 : list.count-1)
        if list.indices.contains(next) { model.path = [list[next].id] }
    }
    private func turnPage(_ by: Int) {
        guard let now = model.viewing, let photos = model.item(now.item)?.pictures, let i = photos.firstIndex(where:{ $0.id == now.photo }), photos.indices.contains(i+by) else { return }
        model.viewing?.photo = photos[i+by].id
    }
    // One step back, whatever is in front.
    @discardableResult func escape() -> Bool {
        switch front {
        case .cover, .opening: return false
        case .notice: model.notice = nil
        case .question: stay()
        case .sharing: model.sharing = nil
        case .people:
            guard !model.people.working else { break }
            switch model.people.page { case .card: model.closeCard(); case .received: model.closeReceived(); default: model.closeShare() }
        case .viewer: model.viewing = nil; model.closeFile()
        case .cloud: if !model.desk.working { if model.desk.page == .pin { if !model.pin.busy { model.closePin() } } else { model.desk.page = nil } }
        case .settings:
            if model.people.page == .people { if !model.people.working, model.people.removing == nil { model.people.step == .list ? model.closePeople() : model.go(.list) } else { model.keepPerson() } }
            else if model.backup.page == nil { model.settings = false } else if !model.backup.isWorking { model.closeBackup() }
        case .form: closeForm()
        case .nothing:
            if !search.isEmpty { search.clear() }
            else if model.path.count > 1 { model.path.removeLast() }
            else if !model.path.isEmpty { model.path = [] }
            else { return false }
        }
        return true
    }
    private func stay() { if leaving != nil { leaving = nil } else if model.desk.question != nil { model.desk.question = nil } else { model.bin.question = nil } }

    // The form
    func closeForm() {
        guard let form = model.form, !form.saving else { return }
        if form.cutting != nil { if !form.busy { form.cutting = nil } }
        else if form.checking != nil { form.checking = nil }
        else if form.waitsToSave { form.waitsToSave = false }
        else if form.hasWork { leaving = .form } else { model.form = nil }
    }
    func leave() {
        let what = leaving
        leaving = nil; waiting = nil
        model.form = nil
        if what == .app { quit() }
    }

    // Copies what is open. Text that somebody selected goes first.
    var copies: Field? { front == .nothing ? current?.headCopy : nil }
    func copy() { if let field = copies, let item = current { model.copy(field,of:item) } }
    func copyCode() { if front == .nothing, let item = current, !item[.code].isEmpty { model.copy(.code,of:item) } }

    // Pictures and files. On an item they go into its form, anywhere else they begin a new one.
    func target(at point: CGPoint) -> Target? {
        switch front {
        case .form: return model.form.map { $0.busy || $0.cutting != nil } == false ? .form : nil
        case .nothing:
            if let row = rows.first(where:{ id,frame in frame.contains(point) && found.contains { $0.id == id } }) { return .item(row.key) }
            return page.contains(point) && current != nil ? current.map { .item($0.id) } : .new
        default: return nil
        }
    }
    // Where a picture goes that has no place of its own, such as a pasted one.
    var usualTarget: Target? { front == .form ? target(at:.zero) : front != .nothing ? nil : current.map { .item($0.id) } ?? .new }
    func take(_ target: Target,_ read: @escaping @Sendable () async throws -> Arriving) async {
        guard model.isOpen else { return }
        switch target {
        case .form: break
        case .item(let id): model.path = [id]; model.edit(id)
        case .new: model.add(nil)
        }
        if let form = model.form { await take(into:form,read) }
    }
    func take(into form: CardForm,_ read: @escaping @Sendable () async throws -> Arriving) async {
        waiting = nil
        // Locked while it is read, or before anybody said what it is: it is dropped, and the form says so.
        await model.bring(into:form,[read],waits:{ [weak self] arriving in
            guard form.picksKind else { return false }
            self?.waiting = (form.id,arriving)
            return true
        })
    }

    // Once it is said what it is, the picture or file follows.
    func goOn(_ form: CardForm) {
        guard let next = waiting, next.form == form.id else { return }
        waiting = nil
        Task { await model.arrive(next.arriving,into:form) }
    }

    // Emptied with everything else at every lock (AppModel.locked).
    private func locked() {
        search.clear(); target = nil; rows = [:]
        if waiting != nil { waiting = nil; model.form?.problem = CardForm.dropped }     // nothing was said about it yet
        if leaving == .form { leaving = nil }
        SafeCopy.lock()
        SendOut.lock()
        openPanel?.cancel(nil)
        openPanel = nil
    }
}
