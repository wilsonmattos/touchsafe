import LinkPresentation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// Opens the system's share sheet at the place where this view is. It gets a picture from memory, or a file from its
// decrypted copy, which AppModel erases as soon as sharing ends.
struct ShareAnchor: UIViewControllerRepresentable {
    @Environment(AppModel.self) private var model
    enum Handing: Equatable { case picture(Packet), file(OpenedFile) }
    let handing: Handing?, done: @MainActor () -> Void
    init(packet: Packet?,done: @escaping @MainActor () -> Void) { handing = packet.map(Handing.picture); self.done = done }
    init(sharing: Sharing?,done: @escaping @MainActor () -> Void) {
        switch sharing { case .sheet(let packet): handing = .picture(packet); case .file(let file): handing = .file(file); default: handing = nil }
        self.done = done
    }
    func makeCoordinator() -> Keeper { Keeper() }
    func makeUIViewController(context: Context) -> UIViewController {
        let place = UIViewController()
        place.view.backgroundColor = .clear
        place.view.isUserInteractionEnabled = false
        return place
    }
    func updateUIViewController(_ place: UIViewController,context: Context) {
        let keeper = context.coordinator
        guard keeper.handing != handing else { return }
        keeper.handing = handing
        keeper.close()
        guard let handing else { return }
        // The system may report after a lock: then nothing is copied, and what is shared by then stays open.
        let asked = SystemPanel(model), ended = done
        let done: @MainActor () -> Void = { [model] in asked.answer(model) { ended() } }
        Task { @MainActor in
            // Not while SwiftUI is still drawing or another page is still moving.
            for _ in 0..<20 where place.view.window == nil || place.transitionCoordinator != nil || Self.top(of:place)?.isBeingDismissed == true {
                try? await Task.sleep(for:.milliseconds(100))
            }
            guard keeper.handing == handing else { return }
            guard place.view.window != nil else { done(); return }
            let sheet = Self.sheet(handing,done) { [model] jpeg in asked.answer(model) { model.copyPicture(jpeg) } }
            // Only the iPad shows the sheet as a popover. On the iPhone a source view has been reported to stop the
            // handler from being called on iOS 26.
            if place.traitCollection.userInterfaceIdiom == .pad {
                sheet.popoverPresentationController?.sourceView = place.view
                sheet.popoverPresentationController?.sourceRect = place.view.bounds
            }
            keeper.sheet = sheet
            place.present(sheet,animated:true)
            // The system shows it a moment later and says nothing until then. Once only: asked again, it would
            // show one and hand back another. A lock in this moment still has to close what comes after it.
            for _ in 0..<50 {
                if sheet.presentingViewController != nil {
                    if keeper.handing != handing { Keeper.close(sheet) }
                    return
                }
                try? await Task.sleep(for:.milliseconds(100))
            }
            if keeper.handing == handing { done() }       // it never came, and Share must not stay dead
        }
    }
    private static func top(of place: UIViewController) -> UIViewController? { place.view.window?.rootViewController?.presentedViewController }
    private static func sheet(_ handing: Handing,_ done: @escaping @MainActor () -> Void,_ keep: @escaping @MainActor (Data) -> Void) -> UIActivityViewController {
        switch handing {
        case .picture(let packet): return sheet(packet,done,keep)
        case .file(let file):
            // Under its own name. Copy would leave the whole file on the clipboard for good, so it is not offered. Save to Files
            // and, for a file that is a picture, Save Image stay: the person chooses.
            let sheet = UIActivityViewController(activityItems:[HandedFile(file.url)],applicationActivities:nil)
            sheet.excludedActivityTypes = [.copyToPasteboard,.addToReadingList,.assignToContact]
            sheet.completionWithItemsHandler = { _,_,_,_ in done() }
            return sheet
        }
    }
    private static func sheet(_ packet: Packet,_ done: @escaping @MainActor () -> Void,_ keep: @escaping @MainActor (Data) -> Void) -> UIActivityViewController {
        let sheet = UIActivityViewController(activityItems:[Handed(packet)],applicationActivities:nil)
        // Save Image and shared albums are offered (decided on 2026-12-22): the person chooses. iOS asks once whether TouchSafe may
        // add to the photo library, with the words of NSPhotoLibraryAddUsageDescription. Copy stays, but see below.
        sheet.excludedActivityTypes = [.addToReadingList,.assignToContact]
        sheet.completionWithItemsHandler = { type,finished,_,_ in
            // The system's Copy would stay for good. Put in its place: it reaches nearby devices like a copied number, and is gone in 30 seconds.
            if finished, type == .copyToPasteboard { MainActor.assumeIsolated { keep(packet.jpeg) } }
            done()
        }
        return sheet
    }
    // What the sheet gets: the picture as data, and a title.
    private final class Handed: NSObject, UIActivityItemSource {
        let packet: Packet, mark: UIImage?
        // The app's sign, not the picture: the sheet lies open on the screen.
        @MainActor init(_ packet: Packet) {
            let drawing = ImageRenderer(content:AppMark(size:120))
            drawing.scale = 2
            self.packet = packet; mark = drawing.uiImage
        }
        func activityViewControllerPlaceholderItem(_ sheet: UIActivityViewController) -> Any { packet.provider }
        func activityViewController(_ sheet: UIActivityViewController,itemForActivityType type: UIActivity.ActivityType?) -> Any? { packet.provider }
        func activityViewController(_ sheet: UIActivityViewController,subjectForActivityType type: UIActivity.ActivityType?) -> String { packet.name }
        func activityViewController(_ sheet: UIActivityViewController,dataTypeIdentifierForActivityType type: UIActivity.ActivityType?) -> String { UTType.jpeg.identifier }
        func activityViewControllerLinkMetadata(_ sheet: UIActivityViewController) -> LPLinkMetadata? {
            let words = LPLinkMetadata()
            words.title = "Picture from TouchSafe"
            if let image = mark { words.iconProvider = NSItemProvider(object:image) }
            return words
        }
    }
    // A file by its address, with the app's sign and plain words at the top of the sheet: iOS would draw its first page there.
    private final class HandedFile: NSObject, UIActivityItemSource {
        let url: URL, mark: UIImage?
        @MainActor init(_ url: URL) {
            let drawing = ImageRenderer(content:AppMark(size:120))
            drawing.scale = 2
            self.url = url; mark = drawing.uiImage
        }
        func activityViewControllerPlaceholderItem(_ sheet: UIActivityViewController) -> Any { url }
        func activityViewController(_ sheet: UIActivityViewController,itemForActivityType type: UIActivity.ActivityType?) -> Any? { url }
        func activityViewController(_ sheet: UIActivityViewController,subjectForActivityType type: UIActivity.ActivityType?) -> String { url.lastPathComponent }
        func activityViewControllerLinkMetadata(_ sheet: UIActivityViewController) -> LPLinkMetadata? {
            let words = LPLinkMetadata()
            words.title = "File from TouchSafe"
            if let image = mark { words.iconProvider = NSItemProvider(object:image) }
            return words
        }
    }
    // A lock takes the whole page away, and this view with it. The sheet must not stay behind.
    static func dismantleUIViewController(_ place: UIViewController,coordinator: Keeper) { coordinator.handing = nil; coordinator.close() }
    @MainActor final class Keeper {
        var handing: Handing?
        weak var sheet: UIViewController?
        // Asked of the one that shows it, so that whatever the sheet itself has opened goes, too.
        static func close(_ sheet: UIViewController?) { sheet?.presentingViewController?.dismiss(animated:false) }
        func close() { Self.close(sheet); sheet = nil }
    }
}
