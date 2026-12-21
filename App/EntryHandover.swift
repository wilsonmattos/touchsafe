import SwiftUI
import UIKit

// The iPhone and iPad part of Share Entry: the system's share sheet with the sealed file, and the camera that looks
// for the code. The Mac has its own in Mac/EntryWays.swift.

// AirDrop is the way that is meant. Messages, Mail or Files may stay: without the code the file opens nowhere.
struct EntryHandover: View {
    @Environment(AppModel.self) private var model
    let file: URL
    var body: some View {
        Label("The file is locked. Without the code it opens nowhere, also when it goes another way.",systemImage:"lock")
            .font(.body).foregroundStyle(Theme.ink)
            .frame(maxWidth:.infinity,alignment:.leading)
            .background { FileSheet(file:file) { model.entryPanelReported(activity:$0,completed:$1,closePanel:$2) } }
    }
}

// Opens the share sheet once for each file, at the place of this view. A lock takes the view away, and the sheet with it.
private struct FileSheet: UIViewControllerRepresentable {
    let file: URL, done: @MainActor (Bool,Bool,(@escaping @MainActor () -> Void) -> Void) -> Void
    func makeCoordinator() -> Keeper { Keeper() }
    func makeUIViewController(context: Context) -> UIViewController {
        let place = UIViewController()
        place.view.backgroundColor = .clear
        place.view.isUserInteractionEnabled = false
        return place
    }
    func updateUIViewController(_ place: UIViewController,context: Context) {
        let keeper = context.coordinator
        guard keeper.file != file else { return }
        keeper.close()
        keeper.file = file
        let done = done
        Task { @MainActor in
            // Not while the page is still moving in, and not while the app is not in front: after Face ID or Touch ID the
            // scene is inactive for a moment, and the system's sheet is not shown then.
            for _ in 0..<60 where place.view.window == nil || place.transitionCoordinator != nil || place.view.window?.windowScene?.activationState != .foregroundActive {
                try? await Task.sleep(for:.milliseconds(100))
            }
            guard keeper.file == file else { return }
            guard place.view.window != nil else { done(false,false) { $0() }; return }
            let sheet = UIActivityViewController(activityItems:[file],applicationActivities:nil)
            // A file on the clipboard would stay there and travel to nearby devices. The others have no use for it.
            sheet.excludedActivityTypes = [.copyToPasteboard,.saveToCameraRoll,.assignToContact,.print,.addToReadingList]
            // AirDrop leaves its panel open after the send, with "Sent", and reports only when the person closes it. Mail
            // and Messages close it themselves. Since iOS 13 the handler is also called with an activity and no
            // completion while the panel is still up (one was opened and came back): that does not end anything.
            // The code comes when the panel is gone, so that the page under it does not change while it is up.
            sheet.completionWithItemsHandler = { [weak sheet] type,finished,_,_ in
                MainActor.assumeIsolated {
                    guard keeper.file == file else { return }
                    if finished || type == nil { keeper.sheet = nil }       // over: a lock must not close it again
                    done(type != nil,finished) { gone in Keeper.leave(sheet,gone) }
                }
            }
            // Only the iPad shows the sheet as a popover. On the iPhone a source view has been reported to stop the
            // handler from being called on iOS 26.
            if place.traitCollection.userInterfaceIdiom == .pad {
                sheet.popoverPresentationController?.sourceView = place.view
                sheet.popoverPresentationController?.sourceRect = place.view.bounds
            }
            keeper.sheet = sheet
            place.present(sheet,animated:true)
        }
    }
    static func dismantleUIViewController(_ place: UIViewController,coordinator: Keeper) { coordinator.file = nil; coordinator.close() }
    @MainActor final class Keeper {
        var file: URL?
        weak var sheet: UIViewController?
        func close() { sheet?.presentingViewController?.dismiss(animated:false); sheet = nil }
        // Calls `gone` once the panel is off the screen: at once when it is, after its own slide down when that is under
        // way (the usual case: it reports as the person closes it), else after it slid down by itself being asked to.
        // The close that a lock makes is the one above, and has to be at once.
        static func leave(_ sheet: UIViewController?,_ gone: @escaping @MainActor () -> Void) {
            let up = sheet?.presentingViewController != nil, moving = sheet?.isBeingDismissed == true
            switch AppModel.panelLeave(up:up || moving,leaving:moving) {
            case .already: gone()
            case .waitForIt:
                guard let slide = sheet?.transitionCoordinator else { gone(); return }
                slide.animate(alongsideTransition:nil) { _ in MainActor.assumeIsolated { gone() } }
            case .slideDown:
                sheet?.presentingViewController?.dismiss(animated:true) { MainActor.assumeIsolated { gone() } }
            }
        }
    }
}

// The camera, looking for the QR code on the other screen. Nothing it sees is kept.
struct EntryCamera: View {
    @Environment(AppModel.self) private var model
    @State private var camera: (any ScanCamera)?
    @State private var state = Want.asking
    private enum Want { case asking, refused, missing, running }
    var body: some View {
        Group {
            switch state {
            case .running:
                if let camera {
                    GeometryReader { space in CameraPicture(camera:camera,size:space.size) }
                        .aspectRatio(1,contentMode:.fit)
                        .clipShape(RoundedRectangle(cornerRadius:Metrics.corner,style:.continuous))
                        .overlay { RoundedRectangle(cornerRadius:Metrics.corner,style:.continuous).strokeBorder(Theme.mint,lineWidth:3).padding(40) }
                        .frame(maxWidth:420).frame(maxWidth:.infinity)
                        .accessibilityElement().accessibilityLabel("Camera. Hold it over the code on their screen.")
                }
            case .refused:
                VStack(alignment:.leading,spacing:14) {
                    Text("TouchSafe may not use the camera. Allow it in Settings, or type the code.").font(.title3).foregroundStyle(Theme.ink).fixedSize(horizontal:false,vertical:true)
                    BigButton("Open Settings",symbol:"gear",kind:.plain) { model.openSettings() }
                }
            case .missing:
                Text("There is no camera here. Type the code instead.").font(.title3).foregroundStyle(Theme.ink).fixedSize(horizontal:false,vertical:true)
            case .asking:
                ProgressView().frame(maxWidth:.infinity,minHeight:200)
            }
        }
        .task(id:model.showsCover) { if model.showsCover { stop() } else { await begin() } }
        .onDisappear { stop() }
    }
    private func begin() async {
        guard camera == nil else { return }
        guard await model.mayScanEntryCode() else { state = .refused; return }
        guard !model.showsCover, let made = model.entryCamera() else { if !model.showsCover { state = .missing }; return }
        let finder = Finder(), model = model
        made.start({ image,at,_ in
            guard let code = finder.look(image,at:at) else { return }
            Task { @MainActor in await model.openEntry(code) }
        },trouble:{ _ in })
        (camera,state) = (made,.running)
    }
    private func stop() { camera?.stop(); camera = nil; if state == .running { state = .asking } }
}

// Four looks a second at most, and the same code only once: a wrong one would otherwise be tried with every picture.
private final class Finder: @unchecked Sendable {
    private let lock = NSLock()
    private var busy = false, last = 0.0, tried: Set<String> = []
    func look(_ image: CGImage,at now: TimeInterval) -> EntryKey? {     // the time of the picture, from the camera
        guard lock.withLock({ () -> Bool in if busy || now-last < 0.25 { return false }; busy = true; last = now; return true }) else { return nil }
        let found = QRCode.keys(in:image).first
        return lock.withLock {
            busy = false
            guard let found, tried.insert(found.code).inserted else { return nil }
            return found
        }
    }
}
