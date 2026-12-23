import AppKit

// What the system's share menu gets. Its window is macOS's own and can be seen in a shared or recorded screen, unlike ours, so
// it is told to show the app's sign and plain words in place of the picture, the first page or the name of a file. Each is still
// an ordinary item: the ways that are offered stay the same, and the one that is chosen gets the real bytes and the real name.
@MainActor enum Quiet {
    static let picture = "Picture from TouchSafe", file = "File from TouchSafe"
    nonisolated static var sign: NSItemProvider? { NSImage(named:NSImage.applicationIconName).map(NSItemProvider.init(object:)) }
}
// A picture, from memory: Packet fills it.
final class QuietPicture: NSItemProvider, NSPreviewRepresentableActivityItem, @unchecked Sendable {
    var item: Any { self }
    var title: String? { Quiet.picture }
    // Both, or macOS might make one of them from the picture.
    var imageProvider: NSItemProvider? { Quiet.sign }
    var iconProvider: NSItemProvider? { Quiet.sign }
}
// A file, by its address, sealed or not
final class QuietFile: NSObject, NSPasteboardWriting, NSPreviewRepresentableActivityItem {
    let url: URL
    init(_ url: URL) { self.url = url }
    var item: Any { url as NSURL }
    var title: String? { Quiet.file }
    var imageProvider: NSItemProvider? { Quiet.sign }
    var iconProvider: NSItemProvider? { Quiet.sign }
    func writableTypes(for board: NSPasteboard) -> [NSPasteboard.PasteboardType] { (url as NSURL).writableTypes(for:board) }
    func writingOptions(forType type: NSPasteboard.PasteboardType,pasteboard board: NSPasteboard) -> NSPasteboard.WritingOptions { (url as NSURL).writingOptions(forType:type,pasteboard:board) }
    func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? { (url as NSURL).pasteboardPropertyList(forType:type) }
}
