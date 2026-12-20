import Foundation
import Observation

// What the screens know of the Trash. Emptied at every lock, as everything else.
@MainActor @Observable final class TrashBin {
    struct Offer: Equatable { let thing: UUID, title: String }
    fileprivate(set) var trash = Trash()
    var question: TrashQuestion?
    // After a deletion: take it back with one touch. It stays until the person goes on to something else,
    // because nobody should have to hurry to reach a button.
    var offer: Offer?
    fileprivate(set) var busy = false
    func clear() { (trash,question,offer) = (Trash(),nil,nil) }
    func show(_ new: Trash) { trash = new }
}

extension AppModel {
    // The Trash is a page like any other, so that it has the same way back on every device.
    static let trashPage = UUID(uuid:(0x54,0x52,0x41,0x53,0x48,0,0x40,0,0x80,0,0,0,0,0,0,1))

    func openTrash() { if isOpen { path = [Self.trashPage] } }
    func openThrown(_ id: UUID) { if isOpen { path = [Self.trashPage,id] } }
    // As the person sees it now. From a form it is the item the form was opened with.
    func askDelete(_ item: Item,unsaved: Bool = false) { if isOpen, sharing == nil, form?.saving != true, !item.newer { bin.question = .delete(item,unsaved:unsaved) } }
    func askForGood(_ thing: Trash.Thing) { if isOpen, sharing == nil { bin.question = .forGood(thing) } }
    func askEmpty() { if isOpen, !bin.trash.isEmpty { bin.question = .empty(bin.trash) } }

    // Yes to the question that is open.
    func answerTrash() async {
        guard let question = bin.question else { return }
        bin.question = nil
        guard await change(question.change) else { return }
        switch question {
        case .delete(let item,_):
            form = nil
            path = []
            bin.offer = .init(thing:item.id,title:item.shownTitle)
        case .forGood, .empty:
            path = bin.trash.isEmpty ? [] : [Self.trashPage]
            say("Deleted for good")
        }
    }
    // Back in the list, and open: so it is plain where it went.
    func putBack(_ thing: Trash.Thing) async {
        guard await change(.putBack(thing)) else { return }
        path = [thing.owner ?? thing.id]
        say(thing.isPicture ? "The picture is back" : "\(thing.title) is back")
    }
    func takeOffer() async {
        guard let offer = bin.offer, let thing = bin.trash[offer.thing] else { bin.offer = nil; return }
        guard await change(.putBack(thing)) else { return }
        bin.offer = nil
        say("\(offer.title) is back")
    }
    private func change(_ change: TrashChange) async -> Bool {
        guard let session = session, !bin.busy else { return false }
        bin.busy = true
        let turn = visit, done = phone.keepRunning("Trash")
        defer { bin.busy = false; done() }
        do {
            let list = try await session.change(change), trash = await session.trash()
            guard turn == visit else { return false }
            show(list)
            bin.trash = trash
            syncNow()
            phone.feel(.done)
            return true
        } catch {
            guard turn == visit else { return false }
            notice = Notice(title:"Nothing was changed",text:error is LockProblem ? "Try again." : error.localizedDescription)
            phone.feel(.warning)
            return false
        }
    }
}
