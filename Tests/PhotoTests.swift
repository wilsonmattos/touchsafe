import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

private let cleaner = ImagePictureCleaner()
private let marker = "TOUCHSAFE-DEMO"
// Invented: a place in the sea, and a camera that does not exist.
private let facts: [CFString:Any] = [
    kCGImagePropertyGPSDictionary:[kCGImagePropertyGPSLatitude:1.25,kCGImagePropertyGPSLatitudeRef:"N",kCGImagePropertyGPSLongitude:2.5,kCGImagePropertyGPSLongitudeRef:"W"],
    kCGImagePropertyExifDictionary:[kCGImagePropertyExifDateTimeOriginal:"2031:02:03 04:05:06",kCGImagePropertyExifLensModel:marker+" lens",kCGImagePropertyExifUserComment:marker+" words"],
    kCGImagePropertyTIFFDictionary:[kCGImagePropertyTIFFMake:marker+" make",kCGImagePropertyTIFFModel:marker+" model",kCGImagePropertyTIFFDateTime:"2031:02:03 04:05:06"],
    kCGImagePropertyIPTCDictionary:[kCGImagePropertyIPTCCity:marker+" city"]]

private func canvas(_ width: Int,_ height: Int,clear: Bool = false,_ draw: (CGContext) -> Void) -> CGImage {
    let page = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpace(name:CGColorSpace.sRGB)!,
                         bitmapInfo:(clear ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue)!
    draw(page)
    return page.makeImage()!
}
// Left half blue, right half green.
private func halves(_ width: Int,_ height: Int) -> CGImage {
    canvas(width,height) {
        $0.setFillColor(CGColor(srgbRed:0,green:0,blue:1,alpha:1)); $0.fill(CGRect(x:0,y:0,width:width/2,height:height))
        $0.setFillColor(CGColor(srgbRed:0,green:1,blue:0,alpha:1)); $0.fill(CGRect(x:width/2,y:0,width:width-width/2,height:height))
    }
}
private func file(_ image: CGImage,_ type: UTType = .jpeg,_ facts: [CFString:Any] = [:]) -> Data {
    let out = NSMutableData(), made = CGImageDestinationCreateWithData(out,type.identifier as CFString,1,nil)!
    CGImageDestinationAddImage(made,image,facts as CFDictionary)
    CGImageDestinationFinalize(made)
    return out as Data
}
// The colors of one point, counted from the top left.
private func point(_ jpeg: Data,_ x: Int,_ y: Int) -> [Int] {
    let image = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(jpeg as CFData,nil)!,0,nil)!
    var pixel = [UInt8](repeating:0,count:4)
    let page = CGContext(data:&pixel,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
    page.draw(image,in:CGRect(x:-x,y:y-image.height+1,width:image.width,height:image.height))
    return pixel.prefix(3).map(Int.init)
}
private func close(_ a: [Int],_ b: [Int]) -> Bool { zip(a,b).allSatisfy { abs($0-$1) < 40 } }
private func properties(_ data: Data) -> [CFString:Any] {
    CGImageSourceCreateWithData(data as CFData,nil).flatMap { CGImageSourceCopyPropertiesAtIndex($0,0,nil) as? [CFString:Any] } ?? [:]
}
// The parts of a JPEG before the picture itself.
private func parts(_ jpeg: Data) -> Set<UInt8> {
    let b = [UInt8](jpeg)
    var i = 2, found: Set<UInt8> = []
    while i+4 <= b.count, b[i] == 0xff { found.insert(b[i+1]); if b[i+1] == 0xda { break }; i += 2+(Int(b[i+2]) << 8 | Int(b[i+3])) }
    return found
}
// A small file that becomes a huge picture: black, one bit for each point.
private func bomb(_ side: Int) throws -> Data {
    func big(_ n: Int) -> Data { withUnsafeBytes(of:UInt32(n).bigEndian) { Data($0) } }
    func crc(_ data: Data) -> Data {
        var c: UInt32 = ~0
        for byte in data { c ^= UInt32(byte); for _ in 0..<8 { c = c & 1 == 1 ? 0xedb88320 ^ (c >> 1) : c >> 1 } }
        return big(Int(~c))
    }
    func chunk(_ name: String,_ data: Data) -> Data { let all = Data(name.utf8)+data; return big(data.count)+all+crc(all) }
    let raw = Data(count:(side/8+1)*side)
    let adler = big((raw.count % 65521) << 16 | 1)
    let packed = Data([0x78,0x9c])+(try (raw as NSData).compressed(using:.zlib) as Data)+adler
    return Data([0x89,0x50,0x4e,0x47,0x0d,0x0a,0x1a,0x0a])+chunk("IHDR",big(side)+big(side)+Data([1,0,0,0,0]))+chunk("IDAT",packed)+chunk("IEND",Data())
}
private func message(_ body: () async throws -> Void) async -> String? {
    do { try await body(); return nil } catch { return error.localizedDescription }
}
private final class Found: @unchecked Sendable { var notes: [String] = [], done = false }

enum PhotoTests { @MainActor static func run() async {
    // Cleaning
    await test("T-70 a saved photo holds no place, camera or date") {
        for type in [UTType.jpeg,.heic,.tiff,.png] {
            let given = file(halves(400,300),type,facts)
            try expect(properties(given)[kCGImagePropertyGPSDictionary] != nil || type == .png,"\(type): the demo picture has no place, so this proves nothing")
            try expect(given.range(of:Data((marker+" model").utf8)) != nil || type == .png,"\(type): the demo picture names no camera")
            let device = try DemoDevice()
            let visit = try await device.visit()
            let list = try await visit.save(demoCard("Alder"),adding:[NewPhoto(picture:cleaner.clean(given),side:.front)])
            let saved = try await visit.photo(list[0].photos[0].id), left = properties(saved)
            for name in [kCGImagePropertyGPSDictionary,kCGImagePropertyExifDictionary,kCGImagePropertyTIFFDictionary,kCGImagePropertyIPTCDictionary,kCGImagePropertyMakerAppleDictionary] {
                try expect(left[name] == nil,"\(type): the photo has \(name)")
            }
            // Only size, tables and picture: no APP1 to APP15 and no comment.
            try expect(parts(saved).allSatisfy { !(0xe1...0xef).contains($0) && $0 != 0xfe } && parts(saved).contains(0xda),"\(type): the photo has parts \(parts(saved))")
            for text in [marker,"2031","Exif","http"] { try expect(saved.range(of:Data(text.utf8)) == nil,"\(type): \(text) is in the photo") }
        }
    }
    await test("T-70 a picture comes out upright and no longer than 3000 pixels") {
        // Orientation 6: the camera was turned. Left becomes top.
        let turned = try await cleaner.clean(file(halves(400,300),.jpeg,[kCGImagePropertyOrientation:6]))
        try expect(turned.width == 300 && turned.height == 400,"\(turned.width) by \(turned.height)")
        try expect(close(point(turned.jpeg,150,50),[0,0,255]) && close(point(turned.jpeg,150,350),[0,255,0]),"it is not upright")
        for (width,height,expected) in [(4500,3000,[3000,2000]),(600,6000,[300,3000]),(3000,10,[3000,10]),(40,30,[40,30])] {
            let got = try await cleaner.clean(file(halves(width,height)))
            try expect([got.width,got.height] == expected,"\(width) by \(height) became \(got.width) by \(got.height)")
            let real = properties(got.jpeg)
            try expect(real[kCGImagePropertyPixelWidth] as? Int == got.width && real[kCGImagePropertyPixelHeight] as? Int == got.height,"the size is not the one of the file")
        }
        // Where a picture lets something through it is white, not black.
        let hole = try await cleaner.clean(file(canvas(40,40,clear:true) { _ in },.png))
        try expect(close(point(hole.jpeg,20,20),[255,255,255]),"a clear picture became \(point(hole.jpeg,20,20))")
    }
    await test("T-70 any clean picture fits into a photo file") {
        // The worst there is: every point another color.
        let noise = canvas(3000,3000) { arc4random_buf($0.data!,$0.bytesPerRow*$0.height) }
        let clean = try await cleaner.clean(file(noise,.png))
        try expect(clean.width == 3000,"it was made smaller")
        try expect(try PhotoStore.seal(clean.jpeg).file.count <= PhotoStore.limit,"too large to save")
        let photo = NewPhoto(picture:CleanPicture(jpeg:Data(count:PhotoStore.limit),width:1,height:1),side:.front), device = try DemoDevice()
        let said = await message { _ = try await device.visit().save(demoCard("Alder"),adding:[photo]) }
        try expect(said == "This photo is too large to save." && !device.service.exists,"a photo over the limit: \(said ?? "was saved")")
    }
    await test("T-70 what is no picture, or too large, is refused without much memory") {
        let good = file(halves(900,900))
        for (name,data) in [("nothing",Data()),("words",Data("hello".utf8)),("a start only",good.prefix(200)),("chance",Data((0..<5000).map { _ in UInt8.random(in:0...255) }))] {
            let said = await message { _ = try await cleaner.clean(data) }
            try expect(said?.contains("cannot be read") == true,"\(name): \(said ?? "became a photo")")
        }
        let folder = try scratchFolder()
        func child(_ side: Int) async throws -> (String,Int) {
            let url = folder.appendingPathComponent("\(side).png"), data = try bomb(side)
            try data.write(to:url)
            let words = try await startChild(["clean",url.path]).output.split(separator:" ")
            try expect(words.count == 2,"the second program said \(words)")
            return (String(words[0]),Int(words[1])!)
        }
        let huge = try await child(20_000)                  // 400 million points from a small file
        try expect(huge.0 == "refused" && huge.1 < 60,"\(huge.0) with \(huge.1) MB")
        let most = try await child(10_000)                  // the largest that is taken
        try expect(most.0 == "3000x3000" && most.1 < 600,"\(most.0) with \(most.1) MB")
    }

    // Sealing
    await test("T-71 each photo is its own file with its own key") {
        let device = try DemoDevice()
        let visit = try await device.visit()
        let same = demoPhoto("same picture")
        _ = try await visit.save(demoCard("Alder"),adding:[same,same])
        _ = try await visit.save(demoCard("Birch"),adding:[same])
        let all = try device.saved().items.flatMap(\.photos), files = try all.map { try Data(contentsOf:device.folder.photo($0.id)) }
        let vaultKey = device.key.withUnsafeBytes { Data($0) }
        try expect(Set(all.map(\.key)).count == 3 && Set(all.map(\.id)).count == 3 && all.allSatisfy { $0.key?.count == 32 && $0.key != vaultKey },"a key is used twice")
        try expect(Set(files).count == 3 && Set(files.map { $0.suffix(100) }).count == 3,"the same picture gives the same file")
        try expect(try device.photoFiles() == all.map(\.id.uuidString).sorted(),"the files are not one for each photo")
        for (i,entry) in all.enumerated() {
            try expect(entry.file?.size == files[i].count,"the size of the file is not in the vault")
            try expect(files[i].starts(with:Data("TouchSafe/photo/1".utf8)) && files[i].range(of:Data("same picture".utf8)) == nil,"the file can be read")
            try expect(try PhotoStore.open(files[i],id:entry.id,key:entry.key!) == same.picture.jpeg,"it does not open with its own key")
            for key in all.compactMap(\.key)+[vaultKey] where key != entry.key { try await refuses("another key opens it") { _ = try PhotoStore.open(files[i],id:entry.id,key:key) } }
        }
    }
    await test("T-71 no picture and no text lies in the folder unsealed") {
        // Looks after every step, not only at the end.
        let found = Found(), url = try scratchFolder().appendingPathComponent("TouchSafe",isDirectory:true)
        let secrets = ["secret picture","Alder","4000 0000"].map { Data($0.utf8) }
        let device = try DemoDevice(url) { step in
            for name in (try? FileManager.default.subpathsOfDirectory(atPath:FileManager.default.homeDirectoryForCurrentUser.path)) ?? [] {
                let data = FileManager.default.contents(atPath:FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(name).path)
                for secret in secrets where data?.range(of:secret) != nil { found.notes.append("\(step): \(name)") }
            }
            found.done = true
        }
        let visit = try await device.visit()
        let list = try await visit.save(demoCard("Alder"),adding:[demoPhoto("secret picture")])
        _ = try await visit.photo(list[0].photos[0].id)
        try expect(found.done && found.notes.isEmpty,"\(found.notes)")
    }
    await test("T-72 a photo under another photo's name does not open") {
        let device = try DemoDevice()
        let visit = try await device.visit()
        let list = try await visit.save(demoCard("Alder"),adding:[demoPhoto("one"),demoPhoto("two",.back)])
        let (one,two) = (list[0].photos[0].id,list[0].photos[1].id), files = FileManager.default
        let aside = device.folder.url.appendingPathComponent("aside")
        func swap() throws {
            try files.moveItem(at:device.folder.photo(one),to:aside)
            try files.moveItem(at:device.folder.photo(two),to:device.folder.photo(one))
            try files.moveItem(at:aside,to:device.folder.photo(two))
        }
        try swap()
        for id in [one,two] { try await refuses("a photo opened under another name") { _ = try await visit.photo(id) } }
        try swap()
        try expect(try await visit.photo(one) == demoPhoto("one").picture.jpeg,"it does not open under its own name")
        // The ID itself is sealed in: even the right key does not help under another one.
        let entry = try device.saved().photo(one)!, file = try Data(contentsOf:device.folder.photo(one))
        try await refuses("the ID is not part of the seal") { _ = try PhotoStore.open(file,id:two,key:entry.key!) }
        for i in [0,PhotoStore.header.count,PhotoStore.header.count+20,file.count-1] {
            var damaged = file
            damaged[i] ^= 1
            try await refuses("a file with one changed bit at \(i) opened") { _ = try PhotoStore.open(damaged,id:one,key:entry.key!) }
        }
        try files.removeItem(at:device.folder.photo(one))
        let said = await message { _ = try await visit.photo(one) }
        try expect(said?.contains("not on this device yet") == true,"a photo that is not here: \(said ?? "opened")")
    }
    await test("T-73 a text edit writes no photo file") {
        let device = try DemoDevice()
        let visit = try await device.visit()
        var item = try await visit.save(demoCard("Alder"),adding:[demoPhoto("front"),demoPhoto("back",.back)])[0]
        func look() throws -> [String] {
            try ([device.folder.photos]+device.photoFiles().map(device.folder.photos.appendingPathComponent)).map { url in
                var facts = stat()
                try expect(stat(url.path,&facts) == 0,"cannot look at \(url.lastPathComponent)")
                let data = url == device.folder.photos ? Data() : try Data(contentsOf:url)
                return "\(url.lastPathComponent) \(facts.st_ino) \(facts.st_mtimespec.tv_sec).\(facts.st_mtimespec.tv_nsec) \(facts.st_ctimespec.tv_sec).\(facts.st_ctimespec.tv_nsec) \(SHA256.hash(data:data))"
            }
        }
        let before = try look(), vault = try Data(contentsOf:device.folder.vault)
        item.title = "Renamed"; item.fields[.number] = "4000 0000 0000 0010"
        _ = try await visit.save(item,adding:[])
        try expect(try Data(contentsOf:device.folder.vault) != vault,"the edit was not saved")
        try expect(try look() == before,"a photo file was touched")
    }
    await test("T-74 earlier photos stay readable when the app ends while one is added") {
        // T-26 ends it at every step. This is the first photo of all, and opening again that ends as well.
        let start = try DemoDevice()
        _ = try await start.visit().save(demoCard("Alder"),adding:[demoPhoto("front"),demoPhoto("back",.back)])
        let key = start.key.withUnsafeBytes { Data($0).base64EncodedString() }
        var steps = 0
        for n in 1...20 {
            let copy = try scratchFolder().appendingPathComponent("TouchSafe",isDirectory:true)
            try FileManager.default.copyItem(at:start.folder.url,to:copy)
            let child = try await startChild(["save",copy.path,key,"\(n)"])
            guard child.killed else { break }
            steps += 1
            for _ in 0..<3 { _ = try await startChild(["clear",copy.path,key,"1"]) }     // ends while clearing up, again and again
            let device = try DemoDevice(copy,key:start.key)
            let visit = try await device.visit(), all = try device.saved().items.flatMap(\.photos)
            try expect(all.count == (n < 6 ? 2 : 4),"\(child.output): \(all.count) photos")
            for photo in all { _ = try await visit.photo(photo.id) }
            try expect(try device.photoFiles() == all.map(\.id.uuidString).sorted(),"\(child.output): a file was left behind or lost")
        }
        try expect(steps == 8,"\(steps) steps")
    }
    await test("T-75 a second window erases no photo that is just being saved") {
        let device = try DemoDevice(), found = Found()
        _ = try await device.visit().save(demoCard("Alder"),adding:[demoPhoto("old")])
        // Another program opens the same vault at each step of the save.
        let saving = try DemoDevice(device.folder.url,key:device.key) { step in
            let waiting = (try? device.photoFiles()) ?? []
            do { _ = try device.visitNow() } catch { found.notes.append("\(step): the second window does not open, \(error)") }
            if (try? device.photoFiles()) != waiting { found.notes.append("\(step): the second window changed the photos") }
            found.done = found.done || waiting.contains { $0.hasSuffix(".waiting") }
        }
        let visit = try await saving.visit()
        let list = try await visit.save(demoCard("Birch"),adding:[demoPhoto("new"),demoPhoto("new back",.back)])
        try expect(found.done,"nothing was waiting, so this proves nothing")
        try expect(found.notes.isEmpty,"\(found.notes)")
        for photo in list.flatMap(\.photos) { _ = try await visit.photo(photo.id) }
    }
    await test("T-75 a window that is behind erases nothing") {
        // It read the vault, then another one saved a photo and ended before the photo had its name.
        let device = try DemoDevice()
        _ = try await device.visit().save(demoCard("Alder"),adding:[])
        let old = try Data(contentsOf:device.folder.vault)
        let item = try await device.another().open("test").save(demoCard("Birch"),adding:[demoPhoto("new")])[1], id = item.photos[0].id
        try FileManager.default.moveItem(at:device.folder.photo(id),to:device.folder.waiting(id))
        let behind = try DeviceVault.read(DeviceFile.read(old),key:device.key)
        DeviceVault.tidy(behind,in:device.folder,expecting:old)
        try expect(device.folder.has(device.folder.waiting(id)),"the photo was erased")
        let visit = try await device.visit()
        try expect(try device.photoFiles() == [id.uuidString],"it did not get its name")
        try expect(try await visit.photo(id) == demoPhoto("new").picture.jpeg,"it does not open")
    }
    await test("T-80 a finished photo is never erased because nothing names it") {
        let device = try DemoDevice()
        _ = try await device.visit().save(demoCard("Alder"),adding:[demoPhoto("front")])
        let stray = UUID(), bytes = try PhotoStore.seal(Data("demo".utf8),id:stray).file
        try bytes.write(to:device.folder.photo(stray))
        try Data("half".utf8).write(to:device.folder.waiting(stray))
        let visit = try await device.visit()
        _ = try await visit.save(demoCard("Birch"),adding:[demoPhoto("new")])
        _ = try await device.visit()
        try expect(try device.photoFiles().count == 3 && Data(contentsOf:device.folder.photo(stray)) == bytes,"it is gone")
    }
} }
