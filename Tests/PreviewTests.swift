import CoreGraphics
import Foundation

private func flat(_ r: CGFloat,_ g: CGFloat,_ b: CGFloat,_ w: Int = 300,_ h: Int = 189) -> CGImage {
    let c = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.setFillColor(CGColor(srgbRed:r,green:g,blue:b,alpha:1)); c.fill(CGRect(x:0,y:0,width:w,height:h)); return c.makeImage()!
}

enum PreviewTests { @MainActor static func run() async {
    await test("T-170 small pictures are in memory only, and gone at a lock") {
        let device = try DemoDevice(), (model,_,_) = await opened(Services(vault:device.service,pictures:ImagePictureCleaner()))
        await model.takeStep(); model.add()
        guard let form = model.form else { throw Failed(message:"no form") }
        await model.take([try DemoPictures.card(Demo.full[0],.front),try DemoPictures.card(Demo.full[0],.back)],into:form)
        // In the form before it is saved, then in the list and on the page.
        try expect(await model.loadPreview(form.shots[0].id,Previews.row,of:form.front) != nil && model.previews.count == 1,"no small picture in the form")
        try await readingEnds(form); form.item.title = "Harbor"; await model.save(form)
        guard let item = model.items.first, let front = item.front else { throw Failed(message:"not saved") }
        try expect(front.side == .front && item.photos.count == 2,"the wrong picture stands for the card")
        func files() throws -> [String] { try FileManager.default.subpathsOfDirectory(atPath:device.folder.url.deletingLastPathComponent().path).sorted() }
        let before = try files()
        for longest in [Previews.row,Previews.page] { guard let image = await model.loadPreview(front.id,longest) else { throw Failed(message:"no picture of \(longest)") }; try expect(max(image.width,image.height) == longest,"\(image.width) wide") }
        try expect(model.preview(front.id,Previews.row) != nil && model.previews.light(front.id) != nil,"it is not there at once the second time")
        try expect(try files() == before,"a file was written: \(try files())")
        // Locked while one is on its way: it does not arrive.
        let late = Task { await model.loadPreview(item.photos[1].id,Previews.page) }
        await Task.yield(); model.lock()
        let arrived = await late.value
        try expect(arrived == nil && model.previews.count == 0 && model.previews.bytes == 0 && model.previews.light(front.id) == nil,"\(model.previews.count) outlived the lock")
        try expect(await model.loadPreview(front.id,Previews.row) == nil && model.preview(front.id,Previews.row) == nil,"made while locked")
    }
    await test("T-170 a picture that does not open leaves the drawing, and many pictures stay within their limit") {
        let (model,_,_) = await opened(.demo(.lostPhoto)), lost = model.items.first { $0.front != nil }!
        try expect(await model.loadPreview(lost.front!.id,Previews.row) == nil && model.notice == nil,"a lost picture is not quiet")
        let (many,_,_) = await opened(.demo(.many)); try expect(many.items.count == 200,"\(many.items.count)")
        var longest = 0.0, most = 0; let start = Date()
        for item in many.items { let t = Date(); try expect(await many.loadPreview(item.front!.id,Previews.row) != nil,"\(item.title)"); longest = max(longest,Date().timeIntervalSince(t)); most = max(most,many.previews.bytes) }
        print(String(format:"note   200 small pictures of 3000 pixels: %.0f ms each, the slowest %.0f ms, at most %.1f MB",Date().timeIntervalSince(start)*5,longest*1000,Double(most)/1e6))
        for item in many.items.prefix(30) { _ = await many.loadPreview(item.front!.id,Previews.page) }
        try expect(many.previews.bytes <= Previews.limit && many.previews.count > 5,"\(many.previews.bytes) bytes")
        // Scrolled past before it was made: nobody waits for it.
        let fresh = Previews(); fresh.keep(flat(0,0,1),.init(id:UUID(),longest:1)); try expect(fresh.count == 1 && fresh.bytes > 0,"nothing kept")
    }
    await test("T-170 the light behind a red card is gray") {
        for (r,g,b) in [(0.74,0.07,0.12),(0.9,0.2,0.2),(0.5,0.05,0.2),(0.85,0.35,0.25)] as [(CGFloat,CGFloat,CGFloat)] { try expect(PictureLight(flat(r,g,b)) == .gray,"\(r) \(g) \(b) gives a red light") }
        for (r,g,b) in [(0.1,0.3,0.7),(0.1,0.5,0.3),(0.8,0.6,0.2),(0.3,0.2,0.5),(0.9,0.9,0.9)] as [(CGFloat,CGFloat,CGFloat)] {
            guard case .color(let x,let y,let z) = PictureLight(flat(r,g,b)) else { throw Failed(message:"\(r) \(g) \(b) is not red") }
            try expect(abs(x-r) < 0.04 && abs(y-g) < 0.04 && abs(z-b) < 0.04,"another color: \(x) \(y) \(z)")
        }
        // With white print and a gray chip the card is still red.
        try expect(PictureLight(try PictureEdit.upright(DemoPictures.card(Demo.full[0],.front),longest:Previews.row)) == .gray,"the red demo card")
    }
    await test("T-170 a card is round, a page is not") {
        for (w,h) in [(1586,1000),(3000,1892),(1000,1586),(1600,1000)] { try expect(CardPicture.roundness(w,h) > 0.037 && CardPicture.roundness(w,h) < 0.041,"\(w) by \(h) is a card") }
        for (w,h) in [(1420,1000),(1000,1420),(1700,2200),(1000,1000),(1778,1000)] { try expect(CardPicture.roundness(w,h) == 0,"\(w) by \(h) is not a card") }
    }
    await test("T-61 a cleaned picture can be put back as it was taken, until it is saved") {
        let (model,_,_) = await opened(); model.add()
        guard let form = model.form else { throw Failed(message:"no form") }
        let scan = try PictureEdit.jpeg(Scene().drawn(),quality:0.9)
        await model.take([scan],into:form); try await readingEnds(form)
        guard let shot = form.shots.first, let taken = shot.taken, case .new(let clean) = shot.source else { throw Failed(message:"the scan was not cleaned") }
        try expect(taken.width > clean.width && form.added[0].picture == clean,"not the clean one is saved")
        await model.cut(clean.jpeg,into:form,replacing:shot); form.cutting?.swap()
        try expect(form.cutting?.data == taken.jpeg && form.cutting?.asTaken == true,"not the one that was taken")
        form.cutting?.swap(); try expect(form.cutting?.data == clean.jpeg,"no way forward again")
        // Only looked at: nothing is encoded or read a second time.
        form.cutting?.side = .back; await model.finishCutting(form); try expect(form.shots == [{ var s = shot; s.side = .back; return s }()] && form.cutting == nil,"a look changed the picture")
        await model.cut(clean.jpeg,into:form,replacing:form.shots[0]); form.cutting?.swap(); await model.finishCutting(form); try await readingEnds(form)
        guard form.shots.count == 1, case .new(let back) = form.shots[0].source else { throw Failed(message:"no picture") }
        try expect(back.width == taken.width && back.height == taken.height && form.shots[0].taken == nil && form.shots[0].id != shot.id,"it was cleaned again")
        // Turned by hand: the way back to the first one stays.
        await model.take([scan],into:form); try await readingEnds(form); let second = form.shots[1]; guard case .new(let other) = second.source else { return }
        await model.cut(other.jpeg,into:form,replacing:second); form.cutting?.edit.turn(right:true); await model.finishCutting(form)
        try expect(form.shots[1].taken == second.taken && second.taken != nil,"the way back is gone")
    }
} }
