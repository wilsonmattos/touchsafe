import AppKit

// The one place that opens macOS's own share menu. Tests replace it, so that nothing opens on the screen and nothing leaves.
// Gives back what closes the menu. Everything else about a sending is in SendOut.
@MainActor enum HandOff {
    static var menu: @MainActor (_ items: [Any],_ delegate: any NSSharingServicePickerDelegate,_ from: NSView) -> (@MainActor () -> Void) = { items,delegate,view in
        let picker = NSSharingServicePicker(items:items)
        picker.delegate = delegate
        picker.show(relativeTo:view.bounds,of:view,preferredEdge:.minY)
        return { picker.close() }           // and it is held until then
    }
}
