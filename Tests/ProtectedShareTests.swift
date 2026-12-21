import Foundation

// Share Entry with the PIN or the Social Security number ticked: Face ID or Touch ID is asked first, and on a real
// device its sheet sends the app to inactive and back while it is up. The share must still reach the share sheet.

enum ProtectedShareTests { @MainActor static func run() async {
    enum Order { case before, late, slow }
    // The sequence of a real device: inactive when the sheet comes, active again when it goes. `before`: the app is in front
    // again just before the answer arrives. `late`: the answer arrives first, and the app comes to the front a moment after.
    @MainActor func replay(_ model: AppModel,_ device: DemoDevice,_ order: Order) {
        device.during = { [unowned model] in
            await MainActor.run { model.moved(to:.inactive) }
            try? await Task.sleep(for:.milliseconds(150))
            if order == .before { await MainActor.run { model.moved(to:.active) } }
            else { Task { try? await Task.sleep(for:.milliseconds(order == .slow ? 3000 : 300)); await MainActor.run { model.moved(to:.active) } } }
        }
    }
    @MainActor func ready(_ item: Item,ticking name: String,_ order: Order) async throws -> (AppModel,DemoDevice,Item) {
        let device = try DemoDevice(), scratch = try scratchFolder()
        var phone = PhoneActions(); phone.scratch = { scratch }
        let model = AppModel(Services(vault:device.service,pictures:ImagePictureCleaner()),phone:phone); await model.start(); model.moved(to:.active)
        for _ in 0..<400 where !model.isOpen { if !device.folder.has(device.folder.vault) { await model.takeStep() }; try? await Task.sleep(for:.milliseconds(5)) }
        _ = try await model.session!.save(item,adding:[]); model.show(await model.session!.items())
        guard let saved = model.items.first(where:{ $0.title == item.title }) else { throw Failed(message:"no card") }
        model.openShareEntry(saved.id)
        for _ in 0..<400 where model.entry.guarded.isEmpty { try? await Task.sleep(for:.milliseconds(5)) }
        try expect(model.entry.guarded.map(\.name) == [name],"the field cannot be ticked: \(model.entry.guarded)")
        model.entry.choice.guarded = [name]
        replay(model,device,order)
        return (model,device,saved)
    }
    func pinCard() -> Item { var card = demoCard("Alder"); card.fields[.pin] = "4821"; return card }
    func ssnCard() -> Item { Item(kind:.socialSecurity,title:"Social",fields:[.name:"Demo Person",.ssn:"912-34-5678"]) }

    for (number,what,item,name,order) in [(584,"a PIN, the app back in front before the answer",pinCard(),"pin",Order.before),
                                          (585,"a PIN, the answer before the app is back in front",pinCard(),"pin",Order.late),
                                          (586,"a Social Security number, the app back in front before the answer",ssnCard(),"ssn",Order.before),
                                          (587,"a Social Security number, the answer before the app is back in front",ssnCard(),"ssn",Order.late),
                                          (588,"a PIN, the app back in front only 3 seconds after the answer",pinCard(),"pin",Order.slow),
                                          (589,"a Social Security number, the app back in front only 3 seconds after the answer",ssnCard(),"ssn",Order.slow)] {
        await test("T-\(number) Share Entry with \(what), reaches the share sheet") {
            let (model,device,_) = try await ready(item,ticking:name,order)
            await model.sealEntry()
            try expect(device.asked >= 2,"Face ID or Touch ID was not asked")
            guard case .handing(let file) = model.entry.stage else { throw Failed(message:"the share did not reach the share sheet: \(model.entry.stage), \(model.entry.problem ?? "no words")") }
            try expect(model.entry.key != nil && FileManager.default.fileExists(atPath:file.path) && !model.showsCover,"no file, no key, or still covered")
            try expect(model.entry.problem == nil,"a problem is shown: \(model.entry.problem ?? "")")
        }
    }
} }
