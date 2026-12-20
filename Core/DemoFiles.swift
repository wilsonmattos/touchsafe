#if DEBUG
import CoreGraphics
import CoreText
import Foundation

// A made-up file for the simulator and the tests: one page of invented words, as a PDF.
enum DemoFiles {
    static let summary = FileInfo(name:"Benefits Summary.pdf",type:"com.adobe.pdf",size:pdf.count)
    static let marker = "TouchSafe demo file"           // iOS/sim.sh traces looks for these words in the clear
    static let pdf: Data = {
        let page = CGRect(x:0,y:0,width:612,height:792), data = NSMutableData()
        guard let consumer = CGDataConsumer(data:data as CFMutableData),
              let ctx = CGContext(consumer:consumer,mediaBox:nil,[kCGPDFContextTitle as String:marker,kCGPDFContextCreator as String:marker] as CFDictionary) else { return Data(marker.utf8) }
        ctx.beginPDFPage([kCGPDFContextMediaBox as String:page] as CFDictionary)
        func write(_ text: String,_ y: CGFloat,_ size: CGFloat,_ font: String = "Helvetica") {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string:text,attributes:[.init(kCTFontAttributeName as String):CTFontCreateWithName(font as CFString,size,nil)]))
            ctx.textPosition = CGPoint(x:60,y:y)
            CTLineDraw(line,ctx)
        }
        write("Blue Ridge Health",700,28,"Helvetica-Bold")
        write("Summary of Benefits, Family PPO",664,18)
        for (n,line) in ["Member: Alex Morgan","Member ID: BRH 5520 118","Office visit: $25","Specialist: $40","Urgent care: $50","Anytown, a made-up town",marker].enumerated() {
            write(line,600-CGFloat(n)*34,15)
        }
        ctx.endPDFPage()
        ctx.closePDF()
        return data as Data
    }()
}
#endif
