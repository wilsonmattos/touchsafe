#if DEBUG
import Foundation

// By its kind: its place in the list changes when the list grows.
extension Demo { static var note: Item { mixed.first { $0.kind == .note }! } }

// The made-up cards after three devices changed them without knowing of each other.
extension VaultBody {
    static func demoApart() -> VaultBody {
        let here = demo(Demo.full+[Demo.mixed[3],Demo.mixed[4],Demo.note])
        var (phone,pad,mac) = (here,here,here)
        (pad.device,mac.device) = (Demo.id(201),Demo.id(202))
        (pad.names[pad.device],mac.names[mac.device]) = ("iPad","Mac")
        do {
            func edit(_ body: inout VaultBody,_ id: UUID,adding photos: [(UInt8,Side)] = [],_ work: (inout Item) -> Void) throws {
                var item = body.list.first { $0.id == id }!
                work(&item)
                let new = photos.map { (photo:SealedPhoto(id:Demo.id($0.0),key:Data(repeating:7,count:32),file:Data(count:1)),picture:CleanPicture(jpeg:Data(),width:1586,height:1000),side:$0.1) }
                body = try body.saving(item,adding:new,now:demoNow)
            }
            // Two texts and a new picture on each side
            let bank = Demo.full[0].id, gold = Demo.full[1].id, cedar = Demo.full[3].id
            try edit(&phone,bank,adding:[(121,.other)]) { $0.fields[.expires] = "09/31"; $0.fields[.code] = "518" }
            try edit(&pad,bank,adding:[(122,.other)]) { $0.fields[.number] = "4539000012347790"; $0.fields[.expires] = "10/31"; $0.fields[.phone] = nil }
            // Three texts
            try edit(&phone,gold) { $0.fields[.phone] = "800 555 0178" }
            try edit(&pad,gold) { $0.title = "Northwind Platinum" }
            try edit(&mac,gold) { $0.fields[.notes] = "The fee is due in March." }
            // Only pictures: taken out on one side, turned on the other
            try edit(&phone,cedar) { $0.photos[1].side = .other }
            try edit(&pad,cedar) { $0.photos.removeLast() }
            // Deleted there and changed here, the second one for good
            try edit(&phone,Demo.note.id) { $0.title = "Boat Slip, Gate and Dock" }
            pad = try pad.deleting(pad.list.first { $0.id == Demo.note.id }!,now:demoNow)
            try edit(&phone,Demo.mixed[4].id) { $0.fields[.address] = "14 Juniper Lane" }
            pad = try pad.deletingForGood(pad.list.first { $0.id == Demo.mixed[4].id }!,now:demoNow)
        } catch { fatalError("the demo cards do not fit the rules") }
        return phone.combined(with:[pad,mac],now:demoNow)
    }
}
#endif
