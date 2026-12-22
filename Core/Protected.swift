import Foundation

// A PIN and a Social Security number are protected more than a card number. They are covered with the same dots
// whatever they are, also after Show. Each is shown alone, only after Face ID or Touch ID, every time, also while the
// app is open, and for ten seconds. Neither is searched or read from a picture. A PIN is never copied. A Social
// Security number is copied after Face ID or Touch ID in the same step, and the picture of its
// card is veiled until then.

struct Revealed: Equatable, Sendable {
    let item: UUID, field: Field
    var left: Int                       // seconds
}

extension Item {
    // Its pictures show a protected number, so they are veiled.
    var guardsPictures: Bool { kind == .socialSecurity }
}

extension AppModel {
    static let revealSeconds = 10

    func isRevealed(_ field: Field,of item: UUID) -> Bool { revealed?.item == item && revealed?.field == field }
    // The pictures of a guarded item are unveiled while its number is.
    func unveils(_ item: Item) -> Bool { !item.guardsPictures || revealed?.item == item.id }

    // Face ID or Touch ID once more. false: it was refused or canceled, and then nothing is shown, or done.
    // A face that was added to the device during this visit is refused as well, see FaceGuard.stillKnown.
    func confirm(_ reason: Ask,nothing: String = "Nothing was shown.") async -> Bool {
        guard isOpen else { return false }
        let turn = visit
        asking += 1                     // a step at work, see stepRuns
        defer { asking -= 1 }
        do { try await services.vault.confirm(reason.text) } catch {
            let problem = error as? LockProblem
            if turn == visit, isOpen, problem != .canceled {
                say(problem == .newFace ? LockProblem.newFaceDuringVisit(unlockName,nothing) : "\(unlockName) did not confirm it. \(nothing)")
                phone.feel(.warning)
            }
            return false
        }
        // The question of the system covers the app, also after its answer. What it asked for comes when the app is in front
        // again, see inFront. A yes that ends without it is never dropped in silence.
        guard await inFront(after:turn) else {
            if turn == visit, isOpen, !recorded { say("\(nothing) Try again.") }
            return false
        }
        return true
    }

    // Shows a PIN or a Social Security number for ten seconds. Touched while shown, it is covered at once.
    func reveal(_ field: Field,of item: Item) async {
        guard field.isProtected, !item[field].isEmpty || field == .ssn && item.guardsPictures else { return }      // a card without its number still has its picture
        if isRevealed(field,of:item.id) { revealed = nil; return }
        guard mayReveal(item.id) else { return }
        guard await confirm(Ask.show(field)), mayReveal(item.id) else { return }
        show(field,of:item.id,left:Self.revealSeconds,ticks:true)
    }
    // A Social Security number goes to the clipboard like a copied number, nearby devices too. While it is shown no
    // second question is asked: Face ID or Touch ID was given a moment ago.
    func copyProtected(_ field: Field,of item: Item) async {
        guard field == .ssn, isOpen else { return }
        let text = item.clipboard(field)
        guard !text.isEmpty, mayReveal(item.id) else { return }
        if !isRevealed(field,of:item.id) { guard await confirm(.copySSN), mayReveal(item.id) else { return } }
        phone.copy(text,.nearbyDevices)
        phone.feel(.done)
        say("Copied. Gone from the clipboard in 30 seconds.")
    }
    // Only the page in front, with nothing over it.
    private func mayReveal(_ id: UUID) -> Bool {
        isOpen && !showsCover && path.last == id && form == nil && viewing == nil && sharing == nil && !settings && bin.question == nil
    }
    func show(_ field: Field,of item: UUID,left: Int,ticks: Bool) {
        reveals += 1
        let mine = reveals
        revealed = Revealed(item:item,field:field,left:left)
        guard ticks else { return }
        Task {
            while true {
                try? await Task.sleep(for:.seconds(1))
                guard mine == reveals, let now = revealed else { return }
                if now.left <= 1 { revealed = nil; return }
                revealed?.left = now.left-1
            }
        }
    }
}

extension CardForm {
    // In the form the pictures of a guarded item are veiled as well, also a new one, until its number is shown there
    // after Face ID or Touch ID. A picture that is veiled is loaded too small to read, as on the page.
    var unveils: Bool { !item.guardsPictures || open == .ssn }
}
