import AppKit
import SwiftUI

// Draws the app icon and its dark and tinted versions from the sign in App/Sign.swift.
//   xcrun swiftc -parse-as-library Design/icon.swift App/Sign.swift -o /tmp/icon && /tmp/icon App/Assets.xcassets/AppIcon.appiconset
private func color(_ hex: UInt32) -> Color { Color(.sRGB,red:Double(hex >> 16 & 255)/255,green:Double(hex >> 8 & 255)/255,blue:Double(hex & 255)/255) }
private func gray(_ white: Double) -> Color { Color(.sRGB,red:white,green:white,blue:white) }

@main enum Icon {
    // Square and without transparency. The system rounds the corners.
    private static let versions: [(String,Sign.Colors)] = [
        ("AppIcon",.init(ground:[color(0x2EB3A2),color(0x0F6B60)],card:[.white,color(0xE6EBF1)],print:color(0x0F6B60),lines:color(0x7CCBBF))),
        ("AppIcon-dark",.init(ground:[color(0x2B2F31),color(0x121415)],card:[color(0x37C2AF),color(0x137A6D)],print:.white,lines:color(0xB5E8DF))),
        // Only brightness counts here: the system puts the person's own color over it.
        ("AppIcon-tinted",.init(ground:[gray(0.14),gray(0.05)],card:[gray(0.96),gray(0.70)],print:gray(0.10),lines:gray(0.42)))]
    @MainActor static func main() throws {
        guard CommandLine.arguments.count == 2 else { print("icon <folder>"); exit(2) }
        for (name,colors) in versions {
            let drawing = ImageRenderer(content:Sign(size:1024,colors:colors))
            guard let image = drawing.cgImage, let space = CGColorSpace(name:CGColorSpace.sRGB),
                  let page = CGContext(data:nil,width:1024,height:1024,bitsPerComponent:8,bytesPerRow:0,space:space,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else { throw CocoaError(.fileWriteUnknown) }
            page.draw(image,in:CGRect(x:0,y:0,width:1024,height:1024))
            guard let flat = page.makeImage(), let png = NSBitmapImageRep(cgImage:flat).representation(using:.png,properties:[:]) else { throw CocoaError(.fileWriteUnknown) }
            try png.write(to:URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathComponent(name+".png"))
        }
    }
}
