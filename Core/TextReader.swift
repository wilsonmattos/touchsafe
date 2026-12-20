import CoreGraphics
import Foundation
import Vision

// Reads the text of a picture on this device, from memory.
protocol TextReader: Sendable {
    // Turned so many quarters to the right first.
    func page(_ jpeg: Data,turns: Int) async throws -> TextPage
    // The large barcodes of licenses. They are found whichever way they lie.
    func barcodes(_ jpeg: Data) async throws -> [Barcode]
    // The first reading after a start has to wait for the system. Called early, nobody notices.
    func warm() async
}

extension TextReader {
    func warm() async {}
    func barcodes(_ jpeg: Data) async throws -> [Barcode] { [] }
    // A scanned card often lies on its side. Then the picture is turned first, because the order of the lines counts.
    func card(_ jpeg: Data,today: Date = Date()) async throws -> CardReading { try await read(jpeg,.card,today:today) }
    func read(_ jpeg: Data,_ kind: Kind,today: Date = Date()) async throws -> CardReading {
        if kind == .note || kind == .socialSecurity { return CardReading() }      // see CardForm.mayRead
        let bars = kind == .license || kind == .otherID ? (try? await barcodes(jpeg)) ?? [] : []
        var ways = [0,1,3,2]
        while !ways.isEmpty {
            let turns = ways.removeFirst(), page = try await page(jpeg,turns:turns)
            try Task.checkCancellation()
            if turns == 0, page.turns != 0 { ways = [page.turns]; continue }
            var reading = kind == .card ? CardText.read(page,today:today) : DocumentText.read(page,kind,barcodes:bars,today:today)
            if reading.isEmpty { continue }
            for spot in reading.found.keys where bars.isEmpty || reading.found[spot]?.origin == .print { reading.found[spot]?.turns = turns }
            for i in reading.printed.indices { reading.printed[i].turns = turns }
            for length in reading.codes.keys { reading.codes[length]?.turns = turns }
            return reading
        }
        return CardReading()
    }
}

struct VisionTextReader: TextReader {
    static let limit: TimeInterval = 120        // seconds for one picture. It takes about one, and the first one after a start longer.
    // One at a time, because each holds a whole picture.
    private static let queue = DispatchQueue(label:"com.rapidcrush.touchsafe.text",qos:.userInitiated)

    func warm() async {
        guard let blank = CGContext(data:nil,width:64,height:64,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage(),
              let jpeg = try? PictureEdit.jpeg(blank,quality:0.5) else { return }
        _ = try? await page(jpeg,turns:0)
    }
    func page(_ jpeg: Data,turns: Int) async throws -> TextPage {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false  // it would make words out of numbers
        request.recognitionLanguages = ["en-US"]
        request.minimumTextHeight = 0.008       // the small print of the back
        let running = Running(request)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { next in
                Self.queue.async {
                    next.resume(with:Result { try autoreleasepool { try Self.read(jpeg,turns,running) } })
                }
            }
        } onCancel: { running.stop() }
    }
    func barcodes(_ jpeg: Data) async throws -> [Barcode] {
        try await withCheckedThrowingContinuation { next in
            Self.queue.async { next.resume(with:Result { try autoreleasepool {
                let request = VNDetectBarcodesRequest(), image = try PictureEdit.upright(jpeg,longest:ImagePictureCleaner.longest)
                request.symbologies = [.pdf417]
                #if targetEnvironment(simulator)
                request.revision = VNDetectBarcodesRequestRevision1     // the newer ones find nothing in a simulator
                #endif
                try VNImageRequestHandler(cgImage:image).perform([request])
                return (request.results ?? []).compactMap { seen in seen.payloadStringValue.map { Barcode(text:$0,box:CGRect(x:seen.boundingBox.minX,y:1-seen.boundingBox.maxY,width:seen.boundingBox.width,height:seen.boundingBox.height)) } }
            } }) }
        }
    }
    private static func read(_ jpeg: Data,_ turns: Int,_ running: Running) throws -> TextPage {
        try offMain()
        if running.stopped { throw CancellationError() }
        let image = try PictureEdit.upright(jpeg,longest:ImagePictureCleaner.longest,turns:turns)
        let clock = DispatchWorkItem { running.stop() }
        DispatchQueue.global().asyncAfter(deadline:.now()+limit,execute:clock)
        defer { clock.cancel() }
        try VNImageRequestHandler(cgImage:image).perform([running.request])
        if running.stopped { throw CancellationError() }
        let width = CGFloat(image.width), height = CGFloat(image.height)
        var ways = [CGFloat](repeating:0,count:4)       // how much text runs to the right, up, to the left and down
        let lines = (running.request.results ?? []).compactMap { seen -> TextLine? in
            let words = seen.topCandidates(3).map(\.string), box = seen.boundingBox
            guard let first = words.first else { return nil }
            let x = (seen.topRight.x-seen.topLeft.x)*width, y = (seen.topRight.y-seen.topLeft.y)*height
            ways[abs(x) >= abs(y) ? (x >= 0 ? 0 : 2) : (y >= 0 ? 1 : 3)] += max(abs(x),abs(y))
            return TextLine(text:first,box:CGRect(x:box.minX,y:1-box.maxY,width:box.width,height:box.height),others:Array(words.dropFirst()))
        }
        return TextPage(lines:lines,ratio:height/max(1,width),turns:ways.firstIndex(of:ways.max() ?? 0) ?? 0)
    }
    // Stopped from another thread, which is what Vision offers cancel() for.
    private final class Running: @unchecked Sendable {
        let request: VNRecognizeTextRequest
        private let lock = NSLock()
        private var ended = false
        init(_ request: VNRecognizeTextRequest) { self.request = request }
        var stopped: Bool { lock.withLock { ended } }
        func stop() { lock.withLock { ended = true }; request.cancel() }
    }
}
