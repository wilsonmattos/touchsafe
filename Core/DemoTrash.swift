#if DEBUG
import Foundation

// The made-up cards as a vault, so that the simulator and the tests of the screens go through the rules of the real one.
extension VaultBody {
    // Two months after the app began. A deletion from before that would not be believed.
    static let demoNow = born+60*86_400
    static func demo(_ list: [Item]) -> VaultBody {
        var body = VaultBody()
        for (n,item) in list.enumerated() {
            let mark = Mark(count:n+1,device:body.device)
            body.seen[body.device] = mark.count
            let seen = body.seen
            func change(_ value: [String:JSON]) -> Change { Change(mark:mark,seen:seen,value:value) }
            body.items.append(Record(id:item.id,text:[change(Record.words(item))],place:[change(["place":.text("list")])],photos:item.photos.enumerated().map { order,photo in
                PhotoEntry(id:photo.id,file:PhotoFile(key:Data(repeating:7,count:32),size:photo.file.map { PhotoStore.sealedSize(ofFile:$0.size) } ?? 1,width:photo.width,height:photo.height,holds:.init(photo)),added:Added(mark:mark,seen:seen,order:order),
                           state:[change(["side":.text(photo.side.rawValue),"place":.text("list")])])
            }))
        }
        return body
    }
    // A card, a passport and a note, and a voucher that a newer version saved. This one shows it as a plain row.
    static func demoNewer() -> VaultBody {
        var body = demo([Demo.mixed[0],Demo.mixed[3],Demo.mixed[7]])
        let mark = Mark(count:body.count+1,device:body.device)
        body.seen[body.device] = mark.count
        let seen = body.seen, change = { (value: [String:JSON]) in Change(mark:mark,seen:seen,value:value) }
        body.items.append(Record(id:Demo.id(23),text:[change(["kind":.text("voucher"),"title":.text("Spa Day Voucher"),"fields":.object(["barcode":.text("0000 1111 2222")])])],
                                 place:[change(["place":.text("list")])]))
        return body
    }
    // Some of them deleted on different days, and one picture taken out of the first card.
    static func demoTrash() -> VaultBody {
        var body = demo(Demo.full+[Demo.mixed[3],Demo.mixed[4]])
        do {
            func delete(_ title: String,_ days: Int) throws { body = try body.deleting(body.list.first { $0.title == title }!,now:demoNow-days*86_400) }
            try delete("The Very Long Name of a Regional Community Credit Union",29)
            try delete("Alex\u{2019}s Passport",12)
            var first = body.list.first { $0.title == "Harbor Bank" }!
            first.photos.removeLast()
            body = try body.saving(first,adding:[],now:demoNow-3*86_400)
            try delete("Cedar Travel Rewards",0)
        } catch { fatalError("the demo cards do not fit the rules") }
        return body
    }
}
#endif
