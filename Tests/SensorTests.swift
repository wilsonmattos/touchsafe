import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// The way a real iPhone sends the camera's pictures. The looks come upright from the video frames; the photo that is taken
// is about 12 million pixels as the sensor lies, sideways, with the orientation tag that says to turn it to the right, and
// processed more than the frames are: next to a bright card the photo darkens the table a little, as local tone mapping
// does. Drawn cards only. What a drawing cannot show is the phone's own processing, which this only stands in for.
private enum Sensor {
    // The upright picture stored lying, as the sensor has it, with orientation 6 ("right").
    static func photo(_ upright: CGImage) throws -> Data {
        let w = upright.height, h = upright.width
        guard let space = CGColorSpace(name:CGColorSpace.sRGB),
              let ctx = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:space,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else { throw Failed(message:"no room") }
        ctx.translateBy(x:CGFloat(w)/2,y:CGFloat(h)/2); ctx.rotate(by:.pi/2)
        ctx.draw(upright,in:CGRect(x:-CGFloat(upright.width)/2,y:-CGFloat(upright.height)/2,width:CGFloat(upright.width),height:CGFloat(upright.height)))
        let data = NSMutableData()
        guard let image = ctx.makeImage(), let target = CGImageDestinationCreateWithData(data,UTType.jpeg.identifier as CFString,1,nil) else { throw Failed(message:"no photo") }
        let options: [CFString:Any] = [kCGImagePropertyOrientation:Int(6),kCGImageDestinationLossyCompressionQuality:0.9]
        CGImageDestinationAddImage(target,image,options as CFDictionary)
        guard CGImageDestinationFinalize(target) else { throw Failed(message:"no photo") }
        return data as Data
    }
    // The scene with the table next to the card darker, fading out over about a twentieth of the picture's width.
    static func toned(_ scene: DemoScene,_ width: Int) throws -> CGImage {
        guard let base = scene.image(width), let space = CGColorSpace(name:CGColorSpace.sRGB),
              let ctx = CGContext(data:nil,width:base.width,height:base.height,bitsPerComponent:8,bytesPerRow:0,space:space,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else { throw Failed(message:"no picture") }
        let w = CGFloat(base.width), h = CGFloat(base.height)
        ctx.draw(base,in:CGRect(x:0,y:0,width:w,height:h))
        for card in scene.cards {
            let q = scene.quad(card).corners.map { CGPoint(x:$0.x*w,y:h-$0.y*w) }
            for i in 0..<12 {
                ctx.saveGState()
                ctx.addRect(CGRect(x:0,y:0,width:w,height:h)); ctx.addLines(between:q+[q[0]]); ctx.clip(using:.evenOdd)
                ctx.setStrokeColor(CGColor(gray:0,alpha:0.035)); ctx.setLineWidth(w*0.008*CGFloat(i+1)); ctx.setLineJoin(.round)
                ctx.addLines(between:q+[q[0]]); ctx.strokePath()
                ctx.restoreGState()
            }
        }
        guard let done = ctx.makeImage() else { throw Failed(message:"no picture") }
        return done
    }
}

// Looks from upright frames of 1080 by 1440, photos from the sensor. `photo` stands in for what the shutter catches.
@MainActor private final class PhoneCamera: ScanCamera {
    var scene = DemoScene(), photo: (() throws -> Data)?
    private(set) var runs = false, photos = 0
    private var look: (@Sendable (CGImage,TimeInterval,Bool) -> Void)?, clock = 0.0
    var hasLight: Bool { false }
    func start(_ look: @escaping @Sendable (CGImage,TimeInterval,Bool) -> Void,trouble: @escaping @MainActor (CameraTrouble?) -> Void) { self.look = look; runs = true }
    func stop() { runs = false; look = nil }
    func light(_ on: Bool) {}
    func take() async throws -> Data { photos += 1; return try photo?() ?? Sensor.photo(Sensor.toned(scene,3024)) }
    func show(_ times: Int) async {
        guard let image = scene.image(1080) else { return }
        for _ in 0..<times {
            clock += 0.1
            guard let look = look else { break }
            let at = clock
            await Task.detached { look(image,at,false) }.value
            await Task.yield()
        }
        try? await Task.sleep(for:.milliseconds(20))
    }
}

enum SensorTests { @MainActor static func run() async {
    let m = CGPoint(x:0.5,y:2.0/3), desk: (CGFloat,CGFloat,CGFloat) = (0.22,0.22,0.23)
    // A red card on a dark gray desk, well inside the frame and nearly level: the back with its stripe and bright panel.
    let back = DemoScene(cards:[.init(face:.striped(.red),middle:m,width:0.66,angle:1.5)],table:desk,grain:0.01)
    let front = DemoScene(cards:[.init(face:.red,middle:m,width:0.66,angle:1)],table:desk,grain:0.01)
    let empty = DemoScene(cards:[],table:desk,grain:0.01)
    @MainActor func begun(_ camera: PhoneCamera) async throws -> (AppModel,CardForm) {
        var phone = PhoneActions()
        phone.camera = { camera }; phone.mayUseCamera = { true }
        var services = Services.demo(); services.text = QuietReader()
        let model = AppModel(services,phone:phone)
        await model.start(); model.moved(to:.active)
        for _ in 0..<500 where !model.isOpen { try await Task.sleep(for:.milliseconds(10)) }
        model.add(.card); guard let form = model.form else { throw Failed(message:"no form") }
        return (model,form)
    }
    @MainActor func until(_ what: String,_ done: @MainActor () -> Bool) async throws {
        for _ in 0..<1500 { if done() { return }; try? await Task.sleep(for:.milliseconds(10)) }
        throw Failed(message:"never: \(what)")
    }
    @MainActor func shown(_ scan: Scan) -> Bool { if case .shown = scan.phase { return true } else { return false } }
    // Shows looks until a picture is shown or the cutting screen is asked for.
    @MainActor func play(_ camera: PhoneCamera,_ scan: Scan,_ scene: DemoScene) async throws {
        camera.scene = scene
        for _ in 0..<80 where !shown(scan) && scan.uncut == nil {
            if scan.phase == .aiming { await camera.show(1) } else { try? await Task.sleep(for:.milliseconds(20)) }
        }
        try await until("a picture or the cutting screen, \(scan.phase), \(scan.hint)") { shown(scan) || scan.uncut != nil }
    }
    // The cut picture lies level, has the shape of a card, and the stripe of a back is at its top.
    func level(_ jpeg: Data,stripe: Bool) throws -> String? {
        let image = try PictureEdit.upright(jpeg,longest:4000)
        guard let raster = Raster(image,longest:800) else { return "unreadable" }
        let ratio = CGFloat(image.width)/CGFloat(image.height)
        if abs(ratio/1.586-1) > 0.01 { return "\(image.width) by \(image.height)" }
        func at(_ x: CGFloat,_ y: CGFloat) -> SIMD3<Float> { raster.color(x*CGFloat(raster.width),y*CGFloat(raster.height)) }
        if stripe, Raster.light(at(0.5,0.2)) > Raster.light(at(0.5,0.55))-120 { return "no stripe at the top" }
        let d = at(0.006,0.6)-SIMD3<Float>(Float(desk.0),Float(desk.1),Float(desk.2))*255
        if abs(d.x)+abs(d.y)+abs(d.z) < 30 { return "the desk at the edge" }
        return nil
    }

    await test("T-564 the back of a red card on a dark desk, photographed as an iPhone sends it, is cut out by itself at the first snap, and so is the front") {
        try await readerReady()         // turning the cut picture upright reads it, and the first reading waits for the system
        let camera = PhoneCamera(), (model,form) = try await begun(camera)
        model.scan(form); guard let scan = form.scan else { throw Failed(message:"no scan") }
        try await until("the camera") { camera.runs }
        try await play(camera,scan,front)
        guard case .shown(let first,_) = scan.phase else { throw Failed(message:"the front went to cutting by hand after \(camera.photos) photos") }
        if let wrong = try level(first.jpeg,stripe:false) { throw Failed(message:"front: \(wrong)") }
        try expect(camera.photos == 1,"\(camera.photos) photos for the front")
        model.useScan(form)
        camera.scene = empty; await camera.show(8)
        try await play(camera,scan,back)
        guard case .shown(let second,_) = scan.phase else { throw Failed(message:"the back went to cutting by hand after \(camera.photos-1) photos, its corners \(scan.uncut?.frame ?? .zero)") }
        try expect(camera.photos == 2,"\(camera.photos-1) photos for the back")
        if let wrong = try level(second.jpeg,stripe:true) { throw Failed(message:"back: \(wrong)") }
    }
    await test("T-565 a photo in which the card cannot be confirmed is snapped once, and the cutting screen starts on the card the camera saw, not on the frame") {
        try await readerReady()
        let camera = PhoneCamera(), (model,form) = try await begun(camera)
        model.scan(form,again:.back); guard let scan = form.scan else { throw Failed(message:"no scan") }
        try await until("the camera") { camera.runs }
        // The card was seen in the looks, and is gone from the photo, as when it was swept away at the moment of the snap.
        camera.photo = { try Sensor.photo(Sensor.toned(empty,3024)) }
        try await play(camera,scan,back)
        guard let uncut = scan.uncut else { throw Failed(message:"\(scan.phase)") }
        try expect(camera.photos == 1,"snapped \(camera.photos) times")
        // Its corners: around the card of the looks, within a little.
        let q = back.quad(back.cards[0]), tall = 4.0/3
        let xs = q.corners.map(\.x), ys = q.corners.map { $0.y/tall }
        let card = CGRect(x:xs.min()!,y:ys.min()!,width:xs.max()!-xs.min()!,height:ys.max()!-ys.min()!)
        let f = uncut.frame
        try expect(abs(f.minX-card.minX) < 0.04 && abs(f.maxX-card.maxX) < 0.04 && abs(f.minY-card.minY) < 0.04 && abs(f.maxY-card.maxY) < 0.04,
                   "the corners \(f) for the card \(card)")
    }
} }
