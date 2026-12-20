import CryptoKit
import Foundation

// What the second program does, see startChild.
enum Child {
    static let added = [demoPhoto("added front"),demoPhoto("added back",.back)]
    static func item(_ old: [Item]) -> Item { var item = old[0]; item.title = "Changed"; item.photos.removeLast(); return item }
    private final class Counter: @unchecked Sendable { var left: Int; init(_ left: Int) { self.left = left } }

    static func run(_ words: [String]) async -> Never {
        setvbuf(stdout,nil,_IONBF,0)
        do {
            switch words[0] {
            // save <folder> <key> <n>: ends at the n-th step. A kill, so nothing can be cleared up.
            // open: only the opening. forGood: the first item with pictures is deleted for good.
            case "save", "previous", "clear", "open", "forGood":
                let left = Counter(Int(words[3])!)
                let device = try DemoDevice(URL(fileURLWithPath:words[1]),key:SymmetricKey(data:Data(base64Encoded:words[2])!)) { step in
                    left.left -= 1
                    // The end takes a moment to arrive, and until then nothing more may happen.
                    if left.left == 0 { print(step.rawValue); kill(getpid(),SIGKILL); while true { pause() } }
                }
                if words[0] == "previous" {     // what combining will use: the same write with a copy of the vault from before
                    let file = try DeviceFile.read(Data(contentsOf:device.folder.vault)), old = try device.saved()
                    let sealed = try added.map { (photo:try PhotoStore.seal($0.picture.jpeg),picture:$0.picture,side:$0.side) }
                    _ = try DeviceVault.write(old.saving(item(old.list),adding:sealed,now:0),adding:sealed.map(\.photo),in:device.folder,
                                              envelope:file,key:device.key,expecting:Data(contentsOf:device.folder.vault),keepPrevious:true)
                } else {
                    let visit = try await device.visit(), old = await visit.items()
                    if words[0] == "save" { _ = try await visit.save(item(old),adding:added) }
                    if words[0] == "forGood" { _ = try await visit.change(.forGood(.init(item:old.first { !$0.photos.isEmpty }!,owner:nil,days:30))) }
                }
                print("done")
            // clean <file>: the size of the result or "refused", and the most memory it took, in MB.
            case "clean":
                let data = try Data(contentsOf:URL(fileURLWithPath:words[1]),options:.alwaysMapped), before = memory()
                let result = try? await ImagePictureCleaner().clean(data)
                print(result.map { "\($0.width)x\($0.height)" } ?? "refused",memory()-before)
            // export, bring <folder> <key> <file>: the most memory that took, in MB
            case "export", "bring":
                let device = try DemoDevice(URL(fileURLWithPath:words[1]),key:SymmetricKey(data:Data(base64Encoded:words[2])!)), file = URL(fileURLWithPath:words[3])
                let visit = try await device.visit(), before = memory(), result: String
                if words[0] == "export" { let report = try await visit.export(to:file,password:exportPassword) { _ in true }; result = "\(report.pictures) \(report.size)" }
                else {
                    let contents = try await Task.detached { try ExportSource(file).open(exportPassword) { _ in true } }.value
                    result = "\(try await visit.importing(contents) { _ in true }.pictures) 0"
                }
                print(result,memory()-before,before)
            default: exit(2)
            }
            exit(0)
        } catch { print("threw",error); exit(3) }
    }
    private static func memory() -> Int { var use = rusage(); getrusage(RUSAGE_SELF,&use); return use.ru_maxrss >> 20 }
}
