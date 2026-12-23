import Foundation

// Face ID's question as a real iPhone or iPad sends it, played by the test itself: the sheet makes the app inactive,
// and the answer and the app's return come in either order, the return up to seconds after the answer. A simulator asks
// nothing and sends none of it, so these tests are where the order is proven. See DemoFaceSheet in Core/DemoServices.swift.

// The demo vault, with a question that can say no and that plays the sheet's steps into the model.
private final class Sheeted: VaultService, @unchecked Sendable {
    let inner = DemoVault(.every)
    var steps: [DemoFaceSheet.Step] = []
    var refusal: LockProblem?
    var asked: [String] = []
    weak var model: AppModel?
    @MainActor var left = 0             // how often the app still comes or goes for the questions asked so far
    var exists: Bool { inner.exists }
    var unlockName: String { "Face ID" }
    func open(_ reason: String) async throws -> any VaultSession { try await inner.open(reason) }
    func clearLockout() async throws {}
    func setAside() async throws {}
    func pinState() async -> PinState { await inner.pinState() }
    func setPin(_ pin: String,for session: any VaultSession,asking reason: Ask,while pass: StepPass) async throws { try await inner.setPin(pin,for:session,asking:reason,while:pass) }
    func turnOffPin(while pass: StepPass) async throws { try await inner.turnOffPin(while:pass) }
    func stillKnown() async throws {}
    func confirm(_ reason: String) async throws {
        asked.append(reason)
        await MainActor.run { left += steps.filter { if case .scene = $0 { return true } else { return false } }.count }
        await DemoFaceSheet.play(steps) { [weak self] in self?.model?.moved(to:$0); self?.left -= 1 }
        if let refusal { throw refusal }
    }
    // Until all of the sheet has come and gone, in the order "after" that is after the answer.
    @MainActor func played(_ name: String) async throws {
        for _ in 0..<4000 { if left == 0 { return }; try await Task.sleep(for:.milliseconds(5)) }
        throw Failed(message:"\(name): the sheet never went")
    }
}

@MainActor private func sheeted() async throws -> (AppModel,Sheeted,Copies) {
    let vault = Sheeted()
    let (model,copies,_) = await opened(Services(vault:vault,pictures:ImagePictureCleaner()))
    vault.model = model
    await model.takeStep()
    try expect(model.isOpen,"not open")
    return (model,vault,copies)
}
// The orders a device may use. slow is the return measured on iPhones with the Dynamic Island since iOS 18.4, 2.5
// seconds after the answer on average; longer is one that takes longer than that.
private let orders: [(String,[DemoFaceSheet.Step])] = ["first","late","slow","after"].map { ($0,DemoFaceSheet.steps($0)!) }
    + [("longer",[.scene(.inactive),.wait(0.3),.answer,.wait(4.5),.scene(.active)])]
private let settled: Duration = .seconds(5)            // longer than every order, so the sheet has done all it does
// The order is what these prove, so they play it five times as fast. T-502 plays it at the pace of a device.
private let quick = 0.2

enum FaceSheetTests { @MainActor static func run() async {
    await test("T-500 with Face ID's sheet in every order a device may use, a card PIN is shown after the yes and stays for its ten seconds") {
        DemoFaceSheet.pace = quick; defer { DemoFaceSheet.pace = 1 }
        for (name,steps) in orders {
            let (model,vault,_) = try await sheeted()
            guard let card = model.item(Demo.harbor.id) else { throw Failed(message:"no card") }
            vault.steps = steps; model.path = [card.id]
            await model.reveal(.pin,of:card)
            // A sheet that comes only after the answer covers the app for a moment, and no other does.
            try expect(model.isRevealed(.pin,of:card.id) && (!model.showsCover || name == "after" && vault.left > 0),"\(name): not shown after the yes, cover \(model.showsCover)")
            try await vault.played(name)
            try expect(model.isRevealed(.pin,of:card.id) && !model.showsCover,"\(name): the sheet took it away: \(String(describing:model.revealed))")
            try expect(vault.asked == [Ask.showPIN.text],"\(name): asked \(vault.asked)")
            model.lock()
        }
    }
    await test("T-501 with Face ID's sheet in every order, the Social Security number and the PIN of other identification are shown, and the number is copied to nearby devices") {
        DemoFaceSheet.pace = quick; defer { DemoFaceSheet.pace = 1 }
        for (name,steps) in orders {
            let (model,vault,copies) = try await sheeted()
            guard let ssn = model.item(Demo.ssn.id), let other = model.item(Demo.otherID.id) else { throw Failed(message:"no items") }
            vault.steps = steps
            model.path = [ssn.id]; await model.reveal(.ssn,of:ssn)
            try expect(model.isRevealed(.ssn,of:ssn.id) && model.unveils(ssn),"\(name): the number is not shown")
            try await vault.played(name)                // a person looks before the next touch
            model.path = []; model.path = [ssn.id]
            await model.copyProtected(.ssn,of:ssn)
            try expect(copies.texts == ["912345678"] && copies.reach == [.nearbyDevices],"\(name): copied \(copies.texts) \(copies.reach)")
            try expect(model.banner?.text == "Copied. Gone from the clipboard in 30 seconds.","\(name): the words \(model.banner?.text ?? "none")")
            try await vault.played(name)
            model.path = [other.id]; await model.reveal(.pin,of:other)
            try await vault.played(name)
            try expect(model.isRevealed(.pin,of:other.id),"\(name): the PIN of the ID card is not shown")
            model.lock()
        }
    }
    await test("T-502 every step behind Face ID waits for the app to be in front again, however long the sheet takes to go, and a wait that ends without it says so") {
        for (name,steps) in orders {
            let (model,vault,_) = try await sheeted()
            vault.steps = steps
            let yes = await model.confirm(.export)
            try expect(yes && !model.showsCover,"\(name): a yes counted as no")
            model.lock()
        }
        // Still inactive long after the answer, as after a pull at Control Center: nothing is done, and the words say so.
        let (model,vault,_) = try await sheeted()
        guard let card = model.item(Demo.harbor.id) else { throw Failed(message:"no card") }
        model.sheetPatience = .seconds(0.5)
        vault.steps = [.scene(.inactive),.wait(0.2),.answer,.wait(3),.scene(.active)]; model.path = [card.id]
        await model.reveal(.pin,of:card)
        try expect(model.revealed == nil && model.banner?.text == "Nothing was shown. Try again.","shown under the cover, or said nothing: \(model.banner?.text ?? "none")")
    }
    await test("T-503 only the cover of the question's own sheet leaves a shown PIN: a cover that comes later, a recording and leaving the app take it away") {
        DemoFaceSheet.pace = quick; defer { DemoFaceSheet.pace = 1 }
        let (model,vault,_) = try await sheeted()
        guard let card = model.item(Demo.harbor.id) else { throw Failed(message:"no card") }
        vault.steps = DemoFaceSheet.steps("slow")!; model.path = [card.id]
        await model.reveal(.pin,of:card); try expect(model.isRevealed(.pin,of:card.id),"not shown")
        try await Task.sleep(for:.seconds(1.2))
        model.moved(to:.inactive); model.moved(to:.active)          // Control Center, a moment later
        try expect(model.revealed == nil,"a later cover left it shown")
        await model.reveal(.pin,of:card); model.recorded(true)
        try expect(model.revealed == nil,"a recording left it shown"); model.recorded(false)
        vault.steps = DemoFaceSheet.steps("after")!
        await model.reveal(.pin,of:card); model.moved(to:.background)
        try expect(model.revealed == nil && !model.isOpen,"leaving the app did not lock")
    }
    await test("T-504 turning the Access PIN off asks Face ID or Touch ID first, and a no or a cancel leaves it on") {
        DemoFaceSheet.pace = quick; defer { DemoFaceSheet.pace = 1 }
        for (name,steps) in orders.filter({ ["first","slow","after"].contains($0.0) }) {
            let (model,vault,_) = try await sheeted()
            vault.steps = steps; model.openPin()
            try expect(await model.setPin(pinRight,pinRight) && model.pin.state.isOn,"\(name): not set")
            vault.asked = []
            vault.refusal = .failed; await model.turnOffPin()
            try expect(model.pin.state.isOn && model.banner?.text == "Face ID did not confirm it. The Access PIN is still on.","\(name): turned off after a no: \(model.banner?.text ?? "none")")
            let said = model.banner; vault.refusal = .canceled; await model.turnOffPin()
            try expect(model.pin.state.isOn && model.banner == said,"\(name): turned off after a cancel, or words: \(model.banner?.text ?? "none")")
            vault.refusal = nil; await model.turnOffPin()
            try expect(model.pin.state == .off && model.banner?.text == "The Access PIN is turned off.","\(name): not turned off after a yes: \(model.pin.state)")
            try expect(vault.asked == Array(repeating:Ask.turnOffPIN.text,count:3),"\(name): asked \(vault.asked)")
            model.lock()
        }
    }
}}
