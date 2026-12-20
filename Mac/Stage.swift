import AppKit
import SwiftUI
import UniformTypeIdentifiers

// The one window. Nothing in it can be seen in a shared or recorded screen.
final class SafeWindow: NSWindow {
    let stage: Stage
    private let desk: Desk
    init(_ desk: Desk,size: NSSize = NSSize(width:1120,height:760)) {
        self.desk = desk
        stage = Stage(desk)
        super.init(contentRect:NSRect(origin:.zero,size:size),styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],backing:.buffered,defer:true)
        title = "TouchSafe"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        sharingType = .none
        isReleasedWhenClosed = false
        isRestorable = false                // macOS would keep a picture of it
        tabbingMode = .disallowed
        contentMinSize = NSSize(width:740,height:520)
        collectionBehavior = [.fullScreenPrimary]
        acceptsMouseMovedEvents = true
        contentView = stage
        desk.window = self
    }
    override func sendEvent(_ event: NSEvent) { if !desk.key(event) { super.sendEvent(event) } }
}

// The content, and above it the cover with the lock screen. While the cover is there the content is
// hidden as a whole: not drawn, and nothing in it can be reached by a key or VoiceOver.
// Pictures come in here: dropped, pasted, or from a nearby iPhone.
final class Stage: NSView, NSServicesMenuRequestor {
    private let desk: Desk, content: NSView, cover: NSView
    private var model: AppModel { desk.model }
    static let pictures: [NSPasteboard.PasteboardType] = [.png,.tiff,.init(UTType.jpeg.identifier),.init(UTType.heic.identifier)]
    private static let promises = NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }

    init(_ desk: Desk) {
        self.desk = desk
        content = NSHostingView(rootView:DeskView().environment(desk.model).environment(desk).modifier(Sized()).ignoresSafeArea())
        cover = NSHostingView(rootView:CoverView().environment(desk.model).modifier(Sized()).ignoresSafeArea())
        super.init(frame:NSRect(x:0,y:0,width:1120,height:760))
        for view in [content,cover] {
            (view as? any Unsized)?.letsTheWindowDecide()
            view.frame = bounds
            view.autoresizingMask = [.width,.height]
            addSubview(view)
        }
        registerForDraggedTypes([.fileURL]+Self.pictures+Self.promises)
        follow()
    }
    required init?(coder: NSCoder) { nil }
    // Runs again after every change of what it read.
    private func follow() {
        withObservationTracking { show() } onChange: { [weak self] in Task { @MainActor in self?.follow() } }
    }
    // Also called directly, so that the cover is there before macOS draws the next thing.
    func show() {
        let look: NSAppearance? = switch model.look { case .system: nil; case .light: NSAppearance(named:.aqua); case .dark: NSAppearance(named:.darkAqua) }
        if window?.appearance?.name != look?.name { window?.appearance = look }
        let needed = model.showsCover
        guard cover.isHidden == needed || content.isHidden != needed else { return }
        if needed { window?.makeFirstResponder(nil) }
        cover.isHidden = !needed
        content.isHidden = needed
        if !needed, desk.front == .nothing { DispatchQueue.main.async { [desk] in desk.find(selecting:false) } }     // ready to type
    }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); show() }

    // Dropping. A picture may be dropped while another app is in front: the cover opens for as long as the drag is over the window.
    private func spot(_ drag: any NSDraggingInfo) -> Desk.Target? {
        guard model.isOpen else { return nil }
        let at = convert(drag.draggingLocation,from:nil)
        return desk.target(at:CGPoint(x:at.x,y:bounds.height-at.y))
    }
    override func draggingEntered(_ drag: any NSDraggingInfo) -> NSDragOperation {
        if model.isOpen, model.covered { model.moved(to:.active); show() }
        return draggingUpdated(drag)
    }
    override func draggingUpdated(_ drag: any NSDraggingInfo) -> NSDragOperation {
        desk.target = spot(drag)
        return desk.target == nil ? [] : .copy
    }
    override func draggingExited(_ drag: (any NSDraggingInfo)?) {
        desk.target = nil
        if !NSApp.isActive { model.moved(to:.inactive); show() }
    }
    override func performDragOperation(_ drag: any NSDraggingInfo) -> Bool {
        let target = spot(drag)
        desk.target = nil
        guard let target = target else { return false }
        let taken = take(drag.draggingPasteboard,target)
        if taken { NSApp.activate() }
        return taken
    }
    // Only data and files that are there already. A promised file would have to be written somewhere first.
    @discardableResult func take(_ board: NSPasteboard,_ target: Desk.Target) -> Bool {
        if let file = (board.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL])?.first {
            // A shared entry, dropped from Finder: opened, not read as a picture or kept as a file.
            if file.pathExtension.lowercased() == EntryFile.fileEnding { model.entryArrived(file); return true }
            Task { await desk.take(target) { try Incoming.any(file) } }
            return true
        }
        if let type = board.availableType(from:Self.pictures), let data = board.data(forType:type) {
            Task { await desk.take(target) { .picture(try Incoming.checked(data)) } }
            return true
        }
        if board.availableType(from:Self.promises) != nil {
            model.notice = Notice(title:"This picture cannot be dropped here",text:"The other app would have to write it to a file first. Copy it there, then choose Paste here.")
        }
        return false
    }

    // A nearby iPhone. macOS fills the menu item and hands the picture over here.
    override func validRequestor(forSendType send: NSPasteboard.PasteboardType?,returnType: NSPasteboard.PasteboardType?) -> Any? {
        if let type = returnType, NSImage.imageTypes.contains(type.rawValue), desk.usualTarget != nil { return self }
        return super.validRequestor(forSendType:send,returnType:returnType)
    }
    func readSelection(from board: NSPasteboard) -> Bool { desk.usualTarget.map { take(board,$0) } ?? false }
    func writeSelection(to board: NSPasteboard,types: [NSPasteboard.PasteboardType]) -> Bool { false }
}

// A hosting view would otherwise press its own size upon the window.
private protocol Unsized { @MainActor func letsTheWindowDecide() }
extension NSHostingView: Unsized { func letsTheWindowDecide() { sizingOptions = [] } }

// What every screen here gets from the desk: wide, and the text size of the person.
private struct Sized: ViewModifier {
    func body(content: Content) -> some View {
        content.environment(\.horizontalSizeClass,.regular).environment(\.dynamicTypeSize,TextSize.now.kind).tint(Theme.accent)
    }
}
private struct CoverView: View {
    @Environment(AppModel.self) private var model
    var body: some View { Group { if model.showsLock { DoorView() } else { DoorView.closed } }.messages(when:model.showsCover) }
}
