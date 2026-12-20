import CoreGraphics
import Foundation

// Small versions of the saved pictures, for the list and the pages. They are made when somebody looks
// at them, live in memory only, and go at every lock. The oldest ones go first when there are many.
@MainActor final class Previews {
    static let row = 288, page = 1200       // longest side in pixels: a row or the form, and a page
    static let veiled = 14                  // a picture that shows a protected number, until Face ID or Touch ID: too small to read
    static let limit = 48_000_000           // bytes
    struct Key: Hashable { let id: UUID, longest: Int }
    private var all: [Key:(image: CGImage,cost: Int,used: Int)] = [:]
    private var lights: [UUID:PictureLight] = [:]
    private var clock = 0
    private(set) var bytes = 0
    var count: Int { all.count }
    subscript(key: Key) -> CGImage? {
        guard all[key] != nil else { return nil }
        clock += 1; all[key]?.used = clock
        return all[key]?.image
    }
    func keep(_ image: CGImage,_ key: Key) {
        drop(key)
        clock += 1
        let cost = image.bytesPerRow*image.height
        all[key] = (image,cost,clock); bytes += cost
        if lights[key.id] == nil { lights[key.id] = PictureLight(image) }
        while bytes > Self.limit, all.count > 1, let oldest = all.min(by:{ $0.value.used < $1.value.used })?.key { drop(oldest) }
    }
    func light(_ id: UUID) -> PictureLight? { lights[id] }
    private func drop(_ key: Key) { if let gone = all.removeValue(forKey:key) { bytes -= gone.cost } }
    func clear() { all = [:]; lights = [:]; bytes = 0 }

    // So many at a time, or a fast scroll would open a hundred pictures at once. The newest goes first:
    // it is the one that is in view.
    private var running = 0, waiting: [CheckedContinuation<Void,Never>] = []
    func enter() async { if running < 3 { running += 1 } else { await withCheckedContinuation { waiting.append($0) } } }
    func leave() { if let next = waiting.popLast() { next.resume() } else { running -= 1 } }
}

// The color of a picture, for the light behind it. A red one gives a gray light, because words stand in it.
enum PictureLight: Equatable, Sendable {
    case color(r: Double,g: Double,b: Double), gray
    init(_ image: CGImage) {
        let w = 16, h = 10
        var data = [UInt8](repeating:0,count:w*h*4)
        let done = data.withUnsafeMutableBytes { bytes -> Bool in
            guard let space = CGColorSpace(name:CGColorSpace.sRGB), let page = CGContext(data:bytes.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:space,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            page.interpolationQuality = .medium; page.draw(image,in:CGRect(x:0,y:0,width:w,height:h)); return true
        }
        guard done else { self = .gray; return }
        // Strong colors count more than gray ones, or every card would end up gray.
        var sum = (0.0,0.0,0.0), weight = 0.0
        for i in 0..<w*h {
            let (r,g,b) = (Double(data[i*4]),Double(data[i*4+1]),Double(data[i*4+2])), high = max(r,g,b), full = high < 1 ? 0 : (high-min(r,g,b))/high, part = 0.05+full*high/255
            sum.0 += r*part; sum.1 += g*part; sum.2 += b*part; weight += part
        }
        self.init(sum.0/weight/255,sum.1/weight/255,sum.2/weight/255)
    }
    init(_ r: Double,_ g: Double,_ b: Double) { self = Self.isRed(r,g,b) ? .gray : .color(r:r,g:g,b:b) }
    // The same measure as in check.sh, and a little wider.
    static func isRed(_ r: Double,_ g: Double,_ b: Double) -> Bool {
        let high = max(r,g,b), low = min(r,g,b)
        guard r >= high, high > 0, (high-low)/high > 0.2 else { return false }
        let hue = (g-b)*60/(high-low)
        return hue < 28 && hue > -38
    }
}

extension Item {
    // The picture that stands for the whole thing. Without one it is a drawing.
    var front: PhotoInfo? { pictures.first { $0.side == .front } }
}
