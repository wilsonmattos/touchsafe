import SwiftUI
import UIKit

// The system's share sheet with one file, at the place of the view that holds it: for a card or a share on its way to a
// person (Core/PeopleShare.swift), through ShareOut (App/ShareOut.swift). The Mac hands files over in its own way.
//
// `done(activity, completed, closePanel)` reports what the sheet's handler said, `activity` by the name iOS has for it.
// AppModel.panelLeave says how the panel leaves; a send is over only when it completed, or when the panel closed with no
// activity named.

struct FileSheet: UIViewControllerRepresentable {
    let file: URL, done: @MainActor (String?,Bool,(@escaping @MainActor () -> Void) -> Void) -> Void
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
        #if DEBUG
        if AppModel.quietSheet { return }       // it would cover the picture of the page
        #endif
        let done = done
        Task { @MainActor in
            // Not while the page is still moving in, and not while the app is not in front: after Face ID or Touch ID the
            // scene is inactive for a moment, and the system's sheet is not shown then.
            for _ in 0..<60 where place.view.window == nil || place.transitionCoordinator != nil || place.view.window?.windowScene?.activationState != .foregroundActive {
                try? await Task.sleep(for:.milliseconds(100))
            }
            guard keeper.file == file else { return }
            guard place.view.window != nil else { done(nil,false) { $0() }; return }
            let sheet = UIActivityViewController(activityItems:[file],applicationActivities:nil)
            // A file on the clipboard would stay there and travel to nearby devices. The others have no use for it.
            sheet.excludedActivityTypes = [.copyToPasteboard,.saveToCameraRoll,.assignToContact,.print,.addToReadingList]
            // AirDrop leaves its panel open after the send, with "Sent", and reports only when the person closes it. Mail
            // and Messages close it themselves. Since iOS 13 the handler is also called with an activity and no
            // completion while the panel is still up (one was opened and came back): that does not end anything.
            // What follows the send comes when the panel is gone, so that the page under it does not change while it is up.
            sheet.completionWithItemsHandler = { [weak sheet] type,finished,_,_ in
                MainActor.assumeIsolated {
                    guard keeper.file == file else { return }
                    if finished || type == nil { keeper.sheet = nil }       // over: a lock must not close it again
                    done(type?.rawValue,finished) { gone in Keeper.leave(sheet,gone) }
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

