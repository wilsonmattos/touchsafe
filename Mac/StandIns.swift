import AppKit
import SwiftUI
import UniformTypeIdentifiers

// What the shared screens ask of an iPhone and a Mac does not have, or calls by another name.
// With these, the files in App/ compile for the Mac as they are.
typealias UIImage = NSImage
extension NSImage {
    convenience init(cgImage: CGImage) { self.init(cgImage:cgImage,size:NSSize(width:cgImage.width,height:cgImage.height)) }
    enum Orientation { case up, right, down, left }
    // Turned while it is drawn, so nothing of its sharpness is lost.
    convenience init(cgImage: CGImage,scale: CGFloat,orientation: Orientation) {
        let turns = switch orientation { case .up: 0; case .right: 1; case .down: 2; case .left: 3 }
        let w = CGFloat(cgImage.width), h = CGFloat(cgImage.height)
        self.init(size:turns % 2 == 1 ? NSSize(width:h,height:w) : NSSize(width:w,height:h),flipped:false) { space in
            guard let page = NSGraphicsContext.current?.cgContext else { return false }
            page.interpolationQuality = .high
            page.translateBy(x:space.width/2,y:space.height/2); page.rotate(by:CGFloat(turns) * -.pi/2)
            page.draw(cgImage,in:CGRect(x:-w/2,y:-h/2,width:w,height:h))
            return true
        }
    }
    var cgImage: CGImage? { cgImage(forProposedRect:nil,context:nil,hints:nil) }
    var scale: CGFloat { 1 }
}
extension Image { init(uiImage: NSImage) { self.init(nsImage:uiImage) } }

struct SwipeBack: View { var body: some View { EmptyView() } }          // a page on the Mac is left by the list or Escape
enum PointerEffect { case highlight }
extension View { func hoverEffect(_ effect: PointerEffect) -> some View { modifier(Hovered()) } }
// A light veil under the pointer, as buttons on a Mac have it.
private struct Hovered: ViewModifier {
    @State private var over = false
    func body(content: Content) -> some View { content.brightness(over ? 0.035 : 0).onHover { over = $0 } }
}
// The share sheet hangs on a button there. Here the ways out are in Mac/ShareWays.swift.
struct ShareAnchor: View {
    init(packet: Packet?,_ done: @escaping @MainActor () -> Void) {}
    init(sharing: Sharing?,_ done: @escaping @MainActor () -> Void) {}
    var body: some View { EmptyView() }
}
// The one thing that is asked of it: the screen stays on while a file is made or read.
@MainActor final class UIApplication {
    static let shared = UIApplication()
    private var work: NSObjectProtocol?
    var isIdleTimerDisabled: Bool {
        get { work != nil }
        set {
            if newValue, work == nil { work = ProcessInfo.processInfo.beginActivity(options:[.userInitiated,.idleDisplaySleepDisabled],reason:"Backup") }
            if !newValue, let done = work { ProcessInfo.processInfo.endActivity(done); work = nil }
        }
    }
}
enum Keys { case asciiCapable, numberPad }
extension View { func keyboardType(_ keys: Keys) -> some View { self } }
enum Capitals { case never, words, sentences, characters }              // there is no keyboard on the screen to tell
extension View { func textInputAutocapitalization(_ way: Capitals) -> some View { self } }

// A sheet of macOS is a window of its own: the cover would not hide it, and it could be recorded. So whatever the
// shared screens open as a sheet stays inside the one window, as a card over it, or over the card it was opened from.
extension View {
    func sheetOver<Item: Identifiable,Page: View>(item: Binding<Item?>,@ViewBuilder content: @escaping (Item) -> Page) -> some View {
        modifier(SheetInside(item:item.wrappedValue,page:content))
    }
}
private struct SheetInside<Item: Identifiable,Page: View>: ViewModifier {
    @Environment(\.isInCard) private var inCard
    let item: Item?, page: (Item) -> Page
    func body(content: Content) -> some View {
        content.disabled(item != nil).accessibilityHidden(item != nil).overlay {
            if let item = item {
                if inCard { page(item).frame(maxWidth:.infinity,maxHeight:.infinity).background(Theme.paper).id(item.id) } else { Card(wide:600,high:600) { page(item) }.id(item.id) }
            }
        }
    }
}
extension EnvironmentValues { @Entry var isInCard = false }

// iOS has a paste button that asks no question. Here it is a button like the others.
struct BigPasteButton: View {
    private let types: [UTType], paste: ([NSItemProvider]) -> Void
    init(_ types: [UTType],paste: @escaping ([NSItemProvider]) -> Void) { self.types = types; self.paste = paste }
    var body: some View {
        BigButton("Paste",symbol:"doc.on.clipboard",kind:.plain) {
            if types.contains(.plainText) { paste(NSPasteboard.general.string(forType:.string).map { [NSItemProvider(object:$0 as NSString)] } ?? []) }
        }
    }
}
