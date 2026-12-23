import Foundation
import Observation

// The Access PIN, as the screens see it: on the door, and as a page of the settings. See AccessPin.swift.
@MainActor @Observable final class PinDesk {
    fileprivate(set) var state = PinState.off
    var entry = false                           // the door shows the field for the PIN
    var problem: String?                        // of the door, or of the page
    var busy = false
    fileprivate(set) var offering = false       // the page was offered right after the vault was made
    func lock() { (entry,problem,busy,offering) = (false,nil,false,false) }
    func opened() { (entry,problem) = (false,nil) }
}

extension AppModel {
    // Only after Face ID or Touch ID said no or could not ask, and after the faces changed, beside the Recovery Key.
    // Not while a vault without iCloud waits its hour after the faces changed: the PIN waits the same hour.
    var offersPin: Bool {
        guard case .locked(let problem?) = phase, [.canceled,.failed,.lockedOut,.turnedOff,.notEnrolled,.newFace].contains(problem) else { return false }
        return pin.state.isOn
    }
    // What the door says about the PIN before anybody types, such as how long to wait.
    var pinWords: String? { pin.state.words(unlockName) }
    func refreshPin() async {
        let now = await services.vault.pinState()
        pin.state = now
        if !now.isOn { pin.entry = false }
    }
    func usePin() { if offersPin { (pin.entry,pin.problem) = (true,nil) } }
    func leavePin() { (pin.entry,pin.problem) = (false,nil) }
    // Every few seconds while the door waits: the wait ends by itself.
    func tickPin() { if pin.entry, case .waits = pin.state { Task { await refreshPin() } } }

    // Settings
    func offerPin() { (pin.offering,pin.problem) = (true,nil); desk.page = .pin }
    func openPin() { guard isOpen else { return }; (pin.offering,pin.problem) = (false,nil); desk.page = .pin; Task { await refreshPin() } }
    func closePin() {
        let offered = pin.offering
        (pin.offering,pin.problem) = (false,nil)
        if desk.page == .pin { desk.page = nil }
        if offered { beginCloud() }         // iCloud is offered after it
    }
    // The two must be the same. Face ID or Touch ID is asked once more before the PIN is kept, for a first PIN and for a
    // new one, each in its own words (Ask.settingsSteps).
    func setPin(_ first: String,_ again: String) async -> Bool {
        guard isOpen, let session, !pin.busy else { return false }
        if let problem = PinGuard.problem(first) { pin.problem = problem; phone.feel(.warning); return false }
        guard first == again else { pin.problem = "The two PINs are not the same."; phone.feel(.warning); return false }
        let turn = visit, pass = stepPass, reason: Ask = pin.state.isOn ? .changeAccessPIN : .setAccessPIN
        (pin.busy,pin.problem) = (true,nil)
        defer { if turn == visit { pin.busy = false } }
        do {
            let vault = services.vault
            try await untilLock { try await vault.setPin(first,for:session,asking:reason,while:pass) }      // the pass says whether it may still write
            guard turn == visit else { return false }
            await refreshPin()
            guard turn == visit else { return false }
            phone.feel(.done)
            say("Your Access PIN is set.")
            return true
        } catch {
            guard turn == visit else { return false }
            if (error as? LockProblem) == .canceled { return false }
            pin.problem = (error as? LockProblem)?.during(unlockName) ?? error.localizedDescription
            phone.feel(.warning)
            return false
        }
    }
    // Face ID or Touch ID first, as for setting one: whoever finds the app open must not change what opens it. A no or a
    // cancel leaves the PIN on.
    func turnOffPin() async {
        let turn = visit, pass = stepPass
        guard isOpen, !pin.busy, await confirm(.turnOffPIN,nothing:"The Access PIN is still on."), pass.holds else { return }
        do { try await services.vault.turnOffPin(while:pass) } catch {
            if turn == visit, (error as? LockProblem) != .canceled { pin.problem = error.localizedDescription }
            return
        }
        guard turn == visit else { return }
        await refreshPin()
        if turn == visit { say("The Access PIN is turned off.") }
    }
}
