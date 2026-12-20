import SwiftUI

// The app's sign: a card with a fingerprint. Design/icon.swift draws the icon from this same file, so the
// icon and the sign on the lock screen cannot differ. It is our own artwork and the print of the sibling
// app: Apple's symbols may not be used in an icon.
struct Sign: View {
    struct Colors { let ground: [Color], card: [Color], print: Color, lines: Color }
    let size: CGFloat, colors: Colors
    var body: some View {
        ZStack {
            LinearGradient(colors:colors.ground,startPoint:.top,endPoint:.bottom)
            RoundedRectangle(cornerRadius:size*0.09,style:.continuous)
                .fill(LinearGradient(colors:colors.card,startPoint:.top,endPoint:.bottom))
                .shadow(color:.black.opacity(0.18),radius:size*0.02,y:size*0.012)
                .frame(width:size*0.80,height:size*0.58)
            HStack(spacing:size*0.05) {
                Fingerprint().stroke(colors.print,style:StrokeStyle(lineWidth:size*0.031,lineCap:.round,lineJoin:.round)).frame(width:size*0.36,height:size*0.44)
                VStack(alignment:.leading,spacing:size*0.052) {
                    ForEach([0.22,0.22,0.13],id:\.self) { Capsule().fill(colors.lines).frame(width:size*$0,height:size*0.048) }
                }
            }
        }
        .frame(width:size,height:size)
    }
}

// Three ridges around a core, cut off by an oval. Few and thick, so that they are still there at the smallest size.
private struct Fingerprint: Shape {
    // Where a ridge is broken, along its way from the end of the left leg (-1) over the top (0) to the right one (1).
    private static let breaks: [ClosedRange<CGFloat>] = [2...2,0.50...0.64,(-0.50)...(-0.36)]
    func path(in rect: CGRect) -> Path {
        let wide: CGFloat = 100, high: CGFloat = 122, scale = rect.height/(2*high)
        func place(_ x: CGFloat,_ y: CGFloat) -> CGPoint { CGPoint(x:rect.midX+x*scale,y:rect.midY+y*scale) }
        var path = Path()
        path.move(to:place(0,-6)); path.addQuadCurve(to:place(-5,72),control:place(0,36))      // the core
        for ridge in 0..<3 {
            let r = 31*CGFloat(ridge+1)
            var drawing = false
            for i in -200...200 {
                let s = CGFloat(i)/200, way = abs(s), side: CGFloat = s < 0 ? -1 : 1
                let x: CGFloat, y: CGFloat
                if way <= 0.45 {            // the arch
                    let turn = s/0.45 * .pi/2
                    x = r*sin(turn); y = -8-r*1.06*cos(turn)
                } else {                    // a leg, bent a little to the left
                    let down = (way-0.45)/0.55
                    x = side*r-down*down*(side < 0 ? 16 : 20); y = -8+down*128
                }
                guard !Self.breaks[ridge].contains(s), (x/wide)*(x/wide)+((y+2)/high)*((y+2)/high) <= 1 else { drawing = false; continue }
                if drawing { path.addLine(to:place(x,y)) } else { path.move(to:place(x,y)); drawing = true }
            }
        }
        return path
    }
}
