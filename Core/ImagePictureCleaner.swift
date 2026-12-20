import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Draws a picture again, so that nothing but the picture itself is left of it.
// Everything happens in memory. One at a time, because a large picture takes a lot of it.
struct ImagePictureCleaner: PictureCleaner {
    static let longest = 3000                   // pixels
    static let dataLimit = 100_000_000          // bytes of the picture as it arrives
    static let pixelLimit = 100_000_000         // pixels once it is drawn. An iPhone takes 48 million
    private static let queue = DispatchQueue(label:"com.rapidcrush.touchsafe.picture",qos:.userInitiated)

    func clean(_ data: Data) async throws -> CleanPicture {
        try await withCheckedThrowingContinuation { next in
            Self.queue.async { next.resume(with:Result { try autoreleasepool { try Self.finished(Self.draw(data)) } }) }
        }
    }
    func tidied(_ data: Data) async throws -> CleanPicture? {
        try await withCheckedThrowingContinuation { next in
            Self.queue.async { next.resume(with:Result { try autoreleasepool { try CardPicture.tidied(Self.draw(data)).map(Self.finished) } }) }
        }
    }

    private static func draw(_ data: Data) throws -> CGImage {
        try offMain()
        let unreadable = Problem("This picture cannot be read. Choose another one.")
        guard data.count <= dataLimit else { throw Problem("This picture is too large. Choose a smaller one.") }
        let plain = [kCGImageSourceShouldCache:false] as CFDictionary
        guard !data.isEmpty, let source = CGImageSourceCreateWithData(data as CFData,plain), CGImageSourceGetCount(source) > 0 else { throw unreadable }
        let i = CGImageSourceGetPrimaryImageIndex(source)
        // The size is in the first bytes. Nothing has been drawn yet when a picture is refused for it.
        guard let facts = CGImageSourceCopyPropertiesAtIndex(source,i,plain) as? [CFString:Any],
              let width = facts[kCGImagePropertyPixelWidth] as? Int, let height = facts[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { throw unreadable }
        guard width <= pixelLimit/height else { throw Problem("This picture is too large. Choose a smaller one.") }
        let options = [kCGImageSourceCreateThumbnailFromImageAlways:true,       // never the small one inside the file
                       kCGImageSourceCreateThumbnailWithTransform:true,         // upright
                       kCGImageSourceThumbnailMaxPixelSize:min(longest,max(width,height)),
                       kCGImageSourceShouldCache:false] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source,i,options),
              let space = CGColorSpace(name:CGColorSpace.sRGB),
              let page = CGContext(data:nil,width:image.width,height:image.height,bitsPerComponent:8,bytesPerRow:0,space:space,
                                   bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else { throw unreadable }
        let all = CGRect(x:0,y:0,width:image.width,height:image.height)
        page.setFillColor(CGColor(srgbRed:1,green:1,blue:1,alpha:1))            // behind a picture that lets something through
        page.fill(all)
        page.draw(image,in:all)
        guard let drawn = page.makeImage() else { throw unreadable }
        return drawn
    }
    private static func finished(_ drawn: CGImage) throws -> CleanPicture {
        // Only a picture that is nothing but noise needs a second try.
        for quality in [0.85,0.7,0.5,0.3] {
            let jpeg = try encode(drawn,quality)
            if jpeg.count+PhotoStore.extra <= PhotoStore.limit { return CleanPicture(jpeg:jpeg,width:drawn.width,height:drawn.height) }
        }
        throw Problem("This picture is too large. Choose a smaller one.")
    }
    private static func encode(_ image: CGImage,_ quality: Double) throws -> Data {
        let out = NSMutableData()
        guard let file = CGImageDestinationCreateWithData(out,UTType.jpeg.identifier as CFString,1,nil) else { throw Problem("This picture cannot be saved.") }
        CGImageDestinationAddImage(file,image,[kCGImageDestinationLossyCompressionQuality:quality] as CFDictionary)
        guard CGImageDestinationFinalize(file), let bare = stripped(out as Data) else { throw Problem("This picture cannot be saved.") }
        return bare
    }
    // The system writes parts about the picture even when it is given none. All of them go (APP1 to
    // APP15 and comments), so what is left is the size, the tables and the picture. Colors are sRGB,
    // which is what a JPEG without a profile means. nil: this is not a JPEG.
    static func stripped(_ jpeg: Data) -> Data? {
        let bytes = [UInt8](jpeg)
        guard bytes.starts(with:[0xff,0xd8]) else { return nil }
        var out = Data([0xff,0xd8]), i = 2
        while i+4 <= bytes.count, bytes[i] == 0xff {
            let kind = bytes[i+1], size = Int(bytes[i+2]) << 8 | Int(bytes[i+3]), end = i+2+size
            if kind == 0xda { return out+bytes[i...] }          // from here on it is the picture itself
            guard size >= 2, end <= bytes.count else { return nil }
            if !(0xe1...0xef).contains(kind), kind != 0xfe { out += bytes[i..<end] }
            i = end
        }
        return nil
    }
}
