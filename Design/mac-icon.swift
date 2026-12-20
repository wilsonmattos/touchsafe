import AppKit
import SwiftUI

// Draws the Mac icon from the sign in App/Sign.swift. A Mac does not round an icon by itself, so it is drawn
// as Apple asks: 824 of 1024 wide, with round corners, a little shadow and nothing around it.
//   xcrun swiftc -parse-as-library Design/mac-icon.swift App/Sign.swift -o /tmp/mac-icon && /tmp/mac-icon Mac/TouchSafe.icns
private func color(_ hex: UInt32) -> Color { Color(.sRGB,red:Double(hex >> 16 & 255)/255,green:Double(hex >> 8 & 255)/255,blue:Double(hex & 255)/255) }
@main enum MacIcon {
    @MainActor static func main() throws {
        guard CommandLine.arguments.count == 2 else { print("mac-icon <file.icns>"); exit(2) }
        let set = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).iconset")
        try FileManager.default.createDirectory(at:set,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:set) }
        let colors = Sign.Colors(ground:[color(0x2EB3A2),color(0x0F6B60)],card:[.white,color(0xE6EBF1)],print:color(0x0F6B60),lines:color(0x7CCBBF))
        let icon = Sign(size:824,colors:colors).clipShape(RoundedRectangle(cornerRadius:185,style:.continuous)).compositingGroup()
            .shadow(color:.black.opacity(0.3),radius:10,y:10).frame(width:1024,height:1024)
        for points in [16,32,128,256,512] { for scale in [1,2] {
            let drawing = ImageRenderer(content:icon)
            drawing.scale = Double(points*scale)/1024
            guard let image = drawing.cgImage, let png = NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:]) else { throw CocoaError(.fileWriteUnknown) }
            try png.write(to:set.appendingPathComponent("icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
        } }
        let tool = Process()
        tool.executableURL = URL(fileURLWithPath:"/usr/bin/iconutil")
        tool.arguments = ["-c","icns",set.path,"-o",CommandLine.arguments[1]]
        try tool.run(); tool.waitUntilExit()
        exit(tool.terminationStatus)
    }
}
