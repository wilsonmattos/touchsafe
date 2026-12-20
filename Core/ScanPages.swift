import CoreGraphics
import Foundation

// Pages of paper from the camera become one PDF file, made on the device. Each page is one cleaned picture
// and nothing else: no text layer, no place, camera or date in the pictures.
struct ScannedFile: Equatable, Sendable, Identifiable {
    var id = UUID()
    let name: String            // "Scan 2026-12-19.pdf"
    let pdf: Data
    let pages: Int
}

enum ScanPages {
    // A file larger than this is not kept, the limit of every file, so the scan screen stops offering Add Page before it is reached.
    static let most = PhotoStore.fileLimit
    struct Unmade: LocalizedError { var errorDescription: String? { "The pages could not be made into a file. Touch Done again." } }

    // The name has the day it was made, as the person's calendar has it.
    static func name(on date: Date,_ calendar: Calendar = .current) -> String {
        let day = calendar.dateComponents([.year,.month,.day],from:date)
        return String(format:"Scan %04d-%02d-%02d.pdf",day.year ?? 0,day.month ?? 0,day.day ?? 0)
    }

    // Letter and A4 in points, lying. A picture of nearly that shape gets a page of that size, any other one a page of its own shape.
    private static let papers: [CGSize] = [CGSize(width:792,height:612),CGSize(width:842,height:595)]
    static func pageSize(_ width: Int,_ height: Int) -> CGSize {
        let w = CGFloat(max(1,width)), h = CGFloat(max(1,height)), lying = max(w,h)/min(w,h)
        let paper = papers.first { abs($0.width/$0.height/lying-1) < 0.03 } ?? CGSize(width:792,height:792/lying)
        return w >= h ? paper : CGSize(width:paper.height,height:paper.width)
    }

    // Every picture is a JPEG. It goes into the file as it is, without being drawn again.
    static func file(_ jpegs: [Data],on date: Date) throws -> ScannedFile {
        guard !jpegs.isEmpty else { throw Unmade() }
        let out = NSMutableData()
        // The file says only who made it. Quartz adds the dates of the file itself, which the name has anyway.
        let info = [kCGPDFContextCreator:"TouchSafe",kCGPDFContextTitle:name(on:date)] as CFDictionary
        guard let consumer = CGDataConsumer(data:out as CFMutableData), let pdf = CGContext(consumer:consumer,mediaBox:nil,info) else { throw Unmade() }
        for jpeg in jpegs {
            guard let provider = CGDataProvider(data:jpeg as CFData),
                  let image = CGImage(jpegDataProviderSource:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent),
                  image.width > 0, image.height > 0 else { pdf.closePDF(); throw Unmade() }
            var box = CGRect(origin:.zero,size:pageSize(image.width,image.height))
            pdf.beginPage(mediaBox:&box)
            pdf.draw(image,in:box)
            pdf.endPage()
        }
        pdf.closePDF()
        guard out.length > 0, out.length <= most else { throw Unmade() }
        return ScannedFile(name:name(on:date),pdf:out as Data,pages:jpegs.count)
    }
}
