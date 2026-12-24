import SwiftUI

// The only place that knows which device draws: how a color follows light and dark.
#if os(macOS)
typealias NativeColor = NSColor
extension Color { init(native: NSColor) { self.init(nsColor:native) } }
#else
typealias NativeColor = UIColor
extension Color { init(native: UIColor) { self.init(uiColor:native) } }
#endif

// Light gray ground, white groups, and teal for what can be touched. The only other colors
// belong to the things themselves. No red anywhere: it cannot be read on dark by everybody.
enum Theme {
    private static func rgb(_ hex: UInt32) -> NativeColor {
        NativeColor(red:CGFloat(hex >> 16 & 255)/255,green:CGFloat(hex >> 8 & 255)/255,blue:CGFloat(hex & 255)/255,alpha:1)
    }
    private static func one(_ hex: UInt32) -> Color { Color(native:rgb(hex)) }
    private static func pair(_ light: UInt32,_ dark: UInt32) -> Color { Color(native:pairUI(light,dark)) }
    // In the dark a sheet is a step lighter than the page below it, or nobody would see where it ends.
    #if os(macOS)
    private static func pairUI(_ light: UInt32,_ dark: UInt32) -> NSColor { NSColor(name:nil) { $0.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua ? rgb(dark) : rgb(light) } }
    private static func sheetUI(_ light: UInt32,_ dark: UInt32,_ above: UInt32) -> NSColor { pairUI(light,above) }      // a window lies on the desktop
    #else
    private static func pairUI(_ light: UInt32,_ dark: UInt32) -> UIColor { UIColor { $0.userInterfaceStyle == .dark ? rgb(dark) : rgb(light) } }
    private static func sheetUI(_ light: UInt32,_ dark: UInt32,_ above: UInt32) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? rgb($0.userInterfaceLevel == .elevated ? above : dark) : rgb(light) }
    }
    #endif
    static let paperUI = sheetUI(0xF2F2F7,0x000000,0x1C1C1E)
    static let paper = Color(native:paperUI)
    static let raised = Color(native:sheetUI(0xFFFFFF,0x1C1C1E,0x2C2C2E))     // the groups on the ground
    static let panel = pair(0xFFFFFF,0x242427)      // a question over the page
    static let field = Color(native:sheetUI(0xE4E4EA,0x1C1C1E,0x2C2C2E))       // the search, and a step lighter on a sheet
    static let ink = pair(0x0B0D0E,0xFFFFFF)
    static let soft = pair(0x565B62,0xB6BAC0)       // labels. Still over 5 to 1 on the ground
    static let faint = pair(0xA9AEB6,0x6C7077)      // arrows that only decorate
    static let hairline = Color(native:sheetUI(0xDCDCE1,0x38383B,0x48484B))
    static let accent = pair(0x0F6F63,0x3CC2AE)     // what can be touched
    static let accentUI = pairUI(0x0F6F63,0x3CC2AE)
    static let quietUI = pairUI(0xDCECE9,0x16332F)  // behind accent words. Solid, because the paste button needs it
    static let quiet = Color(native:quietUI)
    static let fill = one(0x0F766A)                 // behind white words
    static let night = one(0x0C1116)                // behind a picture, light or dark
    static let nightButton = one(0x2A3540)
    static let mint = one(0x5FE3CC)                 // the edges the camera has found, over any picture
    static let late = pair(0x7A4A00,0xF5C46B)       // an item that has expired
    static let lateBack = pair(0xFCEBC8,0x3B2C10)
    static let mark = [one(0x2EB3A2),one(0x0F6B60)] // the app's own sign, lit from above

    // The light behind a picture. A red picture gives a gray one, because the name stands in it.
    static func light(_ light: PictureLight) -> Color { if case .color(let r,let g,let b) = light { return Color(.sRGB,red:r,green:g,blue:b) } else { return cards[4].light } }

    // The things: each has a light and a deep side of one color.
    struct Body { let light: Color, deep: Color }
    static let cards = [Body(light:one(0x3F86DA),deep:one(0x1F4F96)),Body(light:one(0x8467D6),deep:one(0x4A3494)),
                        Body(light:one(0xC79A45),deep:one(0x7D5A1B)),Body(light:one(0x4B9A6A),deep:one(0x23593A)),
                        Body(light:one(0x66788A),deep:one(0x333F4C))]
    static let passport = Body(light:one(0x3B4F8C),deep:one(0x1C2750))
    static let license = Body(light:one(0x3A9CC4),deep:one(0x1C6486))
    static let insurance = Body(light:one(0x5AA469),deep:one(0x2E6F45))
    static let note = Body(light:one(0xF3C25B),deep:one(0xB9821F))
    static let member = Body(light:one(0x7C74E0),deep:one(0x4740A0))
    static let sheet = one(0xFDFDFE)                // the plastic or paper of a document
    static let sheetDeep = one(0xE6EBF1)
    static let print = one(0x9AA7B5)                // lines that stand for text
    static let gold = one(0xEBD28F)
    static let goldDeep = one(0xC4A24F)
    static let strip = one(0x14181D)
    static let sign = Sign.Colors(ground:mark,card:[.white,sheetDeep],print:mark[1],lines:one(0x7CCBBF))    // the same as in Design/icon.swift
}

#if !os(macOS)      // the sizes for a pointer are in Mac/Sizes.swift
enum Metrics {
    static let row: CGFloat = 78        // smallest height of an item in the list
    static let button: CGFloat = 60     // smallest height of a main button
    static let target: CGFloat = 52     // smallest side of anything that can be touched
    static let gap: CGFloat = 16
    static let corner: CGFloat = 24
    static let column: CGFloat = 600    // on the iPad, text and buttons do not grow with the window
}
#endif

extension View {
    func column() -> some View { frame(maxWidth:Metrics.column).frame(maxWidth:.infinity) }
    func paper() -> some View { background(Theme.paper.ignoresSafeArea()) }
    // What scrolls fades out above it, or below a row at the top, without a line.
    func fade(_ ground: Color,shown: Bool = true,below: Bool = false,height: CGFloat = 18) -> some View {
        overlay(alignment:below ? .bottom : .top) { if shown { LinearGradient(colors:[ground.opacity(0),ground],startPoint:below ? .bottom : .top,endPoint:below ? .top : .bottom).frame(height:height).offset(y:below ? height : -height).allowsHitTesting(false).accessibilityHidden(true) } }
    }
    // A white group on the ground.
    func slab(_ corner: CGFloat = Metrics.corner) -> some View {
        background(Theme.raised,in:RoundedRectangle(cornerRadius:corner,style:.continuous))
            .clipShape(RoundedRectangle(cornerRadius:corner,style:.continuous))
    }
    // The buttons at the top float over what scrolls below them. Large letters would be lost on glass
    // over a button or a picture of nearly their own color, so there the ground is solid.
    @ViewBuilder func floating(solid: Bool) -> some View {
        if solid || Device.now == .mac {
            background(Theme.raised,in:Capsule()).overlay(Capsule().strokeBorder(Theme.hairline,lineWidth:1))
        } else if #available(iOS 26,macOS 26,*) { glassEffect(.regular.interactive(),in:Capsule()) } else {
            background(.regularMaterial,in:Capsule()).overlay(Capsule().strokeBorder(Theme.hairline,lineWidth:1))
        }
    }
}
