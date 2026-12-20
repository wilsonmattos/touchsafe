import QuickLook
import SwiftUI
import UIKit

// A file in Apple's viewer, from its decrypted copy in the temporary folder. Nothing in it can be changed here, and
// closing the viewer, a lock or another file erases the copy (AppModel.opened). The cover window lies above it.
struct FileAnchor: UIViewControllerRepresentable {
    @Environment(AppModel.self) private var model
    let file: OpenedFile?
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
        keeper.file = file
        keeper.close()
        guard let file else { return }
        Task { @MainActor in
            // Not while SwiftUI is still drawing or another page is still moving.
            for _ in 0..<20 where place.view.window == nil || place.transitionCoordinator != nil { try? await Task.sleep(for:.milliseconds(100)) }
            guard keeper.file == file else { return }
            guard place.view.window != nil else { model.closeFile(); return }
            let viewer = QLPreviewController()
            viewer.modalPresentationStyle = .fullScreen        // as every other screen: nothing of the page behind shows
            viewer.dataSource = keeper
            viewer.delegate = keeper
            keeper.closed = { [weak model] in if model?.opened == file { model?.closeFile() } }
            keeper.viewer = viewer
            var top = place
            while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
            top.present(viewer,animated:true)
        }
    }
    // A lock takes the whole page away, and this view with it. The viewer must not stay behind.
    static func dismantleUIViewController(_ place: UIViewController,coordinator: Keeper) { coordinator.file = nil; coordinator.close() }

    @MainActor final class Keeper: NSObject, QLPreviewControllerDataSource, QLPreviewControllerDelegate {
        var file: OpenedFile?, closed: () -> Void = {}
        weak var viewer: QLPreviewController?
        func close() { if let viewer, viewer.presentingViewController != nil { viewer.dismiss(animated:false) }; viewer = nil }
        nonisolated func numberOfPreviewItems(in viewer: QLPreviewController) -> Int { 1 }
        nonisolated func previewController(_ viewer: QLPreviewController,previewItemAt index: Int) -> any QLPreviewItem {
            MainActor.assumeIsolated { (file?.url ?? URL(fileURLWithPath:"/dev/null")) as NSURL }
        }
        // Marking it up would change only the copy, which is erased. So it is not offered.
        nonisolated func previewController(_ viewer: QLPreviewController,editingModeFor item: any QLPreviewItem) -> QLPreviewItemEditingMode { .disabled }
        nonisolated func previewControllerDidDismiss(_ viewer: QLPreviewController) { MainActor.assumeIsolated { closed() } }
    }
}
