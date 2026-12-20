import Foundation

// Share Entry: what the share panel's report does. The send is over when it completed or the panel was closed. Then the
// panel slides down by itself or is waited for, and the code shows at once. A cancel or a failure leaves the person where
// they can send again.

enum AirDropEndTests { @MainActor static func run() async {
    @MainActor func ready() async throws -> (AppModel,Item,URL) {
        let device = try DemoDevice(), scratch = try scratchFolder()
        var phone = PhoneActions(); phone.scratch = { scratch }
        let model = AppModel(Services(vault:device.service,pictures:ImagePictureCleaner()),phone:phone); await model.start(); model.moved(to:.active)
        for _ in 0..<400 where !model.isOpen { if !device.folder.has(device.folder.vault) { await model.takeStep() }; try? await Task.sleep(for:.milliseconds(5)) }
        let card = demoCard("Alder")
        _ = try await model.session!.save(card,adding:[]); model.show(await model.session!.items())
        guard let saved = model.items.first(where:{ $0.title == "Alder" }) else { throw Failed(message:"no card") }
        model.openShareEntry(saved.id); await model.sealEntry()
        guard case .handing(let file) = model.entry.stage else { throw Failed(message:"not handed: \(model.entry.problem ?? "")") }
        return (model,saved,file)
    }
    await test("T-580 a send that finished closes the share panel, and then the code shows at once") {
        let (model,_,file) = try await ready()
        var closed = 0, gone: (@MainActor () -> Void)?
        // The panel takes a moment to leave. The code must not come while it is still on the screen.
        model.entryPanelEnded(true) { done in closed += 1; gone = done }
        try expect(closed == 1,"the panel was not asked to close: \(closed)")
        try expect(model.entry.stage == .handing(file),"the code came before the panel was gone")
        gone?()
        try expect(model.entry.stage == .code && model.entry.key != nil,"no code after the panel left: \(model.entry.stage)")
        try expect(!FileManager.default.fileExists(atPath:file.path),"the sealed file stays after it was sent")
        gone?(); try expect(model.entry.stage == .code,"a second report moved it again")
    }
    await test("T-581 AirDrop reports only when the person closes its panel: the slide down is waited for and the code follows it, and a panel is never closed without the slide") {
        let (model,_,file) = try await ready()
        // Sent, with the panel on its way down: completed, and an activity named, as AirDrop does it.
        var gone: (@MainActor () -> Void)?
        model.entryPanelReported(activity:true,completed:true) { done in gone = done }
        try expect(gone != nil && model.entry.stage == .handing(file),"the code came while the panel was still sliding down")
        gone?()
        try expect(model.entry.stage == .code && model.entry.key != nil,"no code after the slide: \(model.entry.stage)")
        // A panel that is gone shows the code in the same moment.
        let (again,_,_) = try await ready()
        again.entryPanelReported(activity:true,completed:true) { done in done() }
        try expect(again.entry.stage == .code,"the code did not come at once")
        try expect(AppModel.panelLeave(up:true,leaving:false) == .slideDown,"a panel that is up was not slid down")
        try expect(AppModel.panelLeave(up:true,leaving:true) == .waitForIt,"a panel on its way down was cut short")
        try expect(AppModel.panelLeave(up:false,leaving:false) == .already,"a panel that is gone was closed again")
    }
    await test("T-582 an activity that came back does not end the send and the key stays; a cancel or a failed send leaves the choice, and sending again makes a new key") {
        let (model,_,file) = try await ready()
        let key = model.entry.key?.code
        var closed = 0
        // Completed is false and an activity is named: the panel is still up.
        model.entryPanelReported(activity:true,completed:false) { _ in closed += 1 }
        try expect(model.entry.stage == .handing(file) && model.entry.key?.code == key && closed == 0,"it ended the send: \(model.entry.stage)")
        try expect(FileManager.default.fileExists(atPath:file.path),"the sealed file went with it")
        // The person then closes the panel without sending: no activity, not completed.
        model.entryPanelReported(activity:false,completed:false) { _ in closed += 1 }
        try expect(model.entry.stage == .choosing && model.entry.key == nil && closed == 0,"closing the panel did not end it: \(model.entry.stage)")
        // A cancel or a failed send, on a new send.
        do {
        let (model,card,file) = try await ready()
        let first = model.entry.key?.code
        var closed = 0
        model.entryPanelEnded(false) { _ in closed += 1 }
        try expect(model.entry.stage == .choosing && model.entry.key == nil && model.entry.sending == card.id,"not back at the choice: \(model.entry.stage)")
        try expect(closed == 0,"a cancel closed a panel that the person had closed")
        try expect(!FileManager.default.fileExists(atPath:file.path),"the sealed file stays after a cancel")
        await model.sealEntry()
        guard case .handing = model.entry.stage, let second = model.entry.key?.code else { throw Failed(message:"cannot send again: \(model.entry.stage) \(model.entry.problem ?? "")") }
        try expect(second != first,"a new send used the old key")
        model.entryPanelEnded(true) { done in done() }
        try expect(model.entry.stage == .code && model.entry.key?.code == second,"the second send did not end in the code")
        }
    }
    await test("T-583 a report that comes after the lock or after Done changes nothing") {
        let (model,_,_) = try await ready()
        var gone: (@MainActor () -> Void)?
        model.entryPanelEnded(true) { done in gone = done }
        model.lock()
        gone?()
        try expect(model.entry.page == nil && model.entry.key == nil && model.entry.stage == .choosing,"a late report opened a code after the lock: \(model.entry.stage)")
        model.entryPanelEnded(true) { done in done() }
        try expect(model.entry.page == nil && model.entry.key == nil,"a report without a share made a code")
    }
} }
