import CoreImage
import Foundation
import Vision

// A person's code: their card as a QR code (Core/PeopleShare.swift), drawn here and read by the camera.
enum QRCodec {
    // Black on white with the quiet zone around it, each module a sharp square of 12 pixels: no screen smooths its edges.
    static func image(_ text: String) -> CGImage? {
        guard let make = CIFilter(name:"CIQRCodeGenerator") else { return nil }
        make.setValue(Data(text.utf8),forKey:"inputMessage")
        make.setValue("M",forKey:"inputCorrectionLevel")
        guard let made = make.outputImage else { return nil }
        let quiet = made.extent.insetBy(dx:-4,dy:-4)
        let page = made.composited(over:CIImage(color:.white).cropped(to:quiet)).cropped(to:quiet).samplingNearest().transformed(by:CGAffineTransform(scaleX:12,y:12))
        return CIContext(options:[.useSoftwareRenderer:false]).createCGImage(page,from:page.extent.integral)
    }
    // What every QR code in the picture says. A code that holds no text is nil, so one unreadable code among others counts.
    static func payloads(in image: CGImage) -> [String?] {
        let ask = VNDetectBarcodesRequest()
        ask.symbologies = [.qr]
        guard (try? VNImageRequestHandler(cgImage:image,options:[:]).perform([ask])) != nil else { return [] }
        return (ask.results ?? []).map(\.payloadStringValue)
    }
}
