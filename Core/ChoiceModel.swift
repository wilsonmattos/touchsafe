import Foundation
import Observation

// What is picked on the page of the question. Leaving the page changes nothing in the vault.
@MainActor @Observable final class ChoiceDesk {
    var picks = Picks()
    fileprivate(set) var busy = false
}

extension AppModel {
    // A page behind the page of its item, so the way back is the same as everywhere.
    static let choosePage = UUID(uuid:(0x43,0x48,0x4F,0x4F,0x53,0x45,0x40,0,0x80,0,0,0,0,0,0,1))

    func openChoice(_ id: UUID) {
        guard isOpen, sharing == nil, bin.question == nil, item(id)?.question != nil else { return }
        choice.picks = Picks()
        path = [id,Self.choosePage]
    }
    // `question` is the one that was on the screen. What arrived since then is not decided about.
    func finishChoice(_ question: Question) async {
        guard let session = session, !choice.busy, let answer = question.answer(choice.picks) else { return }
        choice.busy = true
        let turn = visit, done = phone.keepRunning("Choosing")
        defer { choice.busy = false; done() }
        do {
            let list = try await session.choose(question,answer), trash = await session.trash()
            guard turn == visit else { return }
            let title = item(question.item)?.shownTitle ?? ""
            show(list)
            bin.show(trash)
            phone.feel(.done)
            if answer == .delete, item(question.item)?.question == nil {
                path = []
                bin.offer = .init(thing:question.item,title:title)
            } else {
                path = [question.item]
                say("Your choice is saved")
            }
            syncNow()
        } catch {
            guard turn == visit else { return }
            notice = Notice(title:"Nothing was changed",text:error is LockProblem ? "Try again." : error.localizedDescription)
            phone.feel(.warning)
        }
    }
}
