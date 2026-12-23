import AppKit
import SwiftUI
import UniformTypeIdentifiers

// The one window. Nothing in it can be seen in a shared or recorded screen.
class SafeWindow: NSWindow {
    static let least = NSSize(width:740,height:520)
    let stage: Stage
    private let desk: Desk, usual: NSSize
    init(_ desk: Desk,size: NSSize = NSSize(width:1120,height:760)) {
        self.desk = desk; usual = size
        stage = Stage(desk)
        super.init(contentRect:NSRect(origin:.zero,size:size),styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],backing:.buffered,defer:true)
        title = "TouchSafe"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        sharingType = .none
        isReleasedWhenClosed = false
        isRestorable = false                // macOS would keep a picture of it
        tabbingMode = .disallowed
        contentMinSize = Self.least
        collectionBehavior = [.fullScreenPrimary]
        acceptsMouseMovedEvents = true
        contentView = stage
        desk.window = self
    }
    override func sendEvent(_ event: NSEvent) { if !desk.key(event) { super.sendEvent(event) } }

    // Every way of opening it comes here, after WindowPlace was asked for the screen: the start, the Dock, the Window menu, a
    // file. One in the Dock comes back as macOS does it.
    func open() {
        if isMiniaturized { deminiaturize(nil) } else { place() }
        makeKeyAndOrderFront(nil)
    }
    private var placed: (size: NSSize,full: NSSize)?        // the size it was given here, and the one it has where there is room
    private var macOSPlaces: Bool { isMiniaturized || styleMask.contains(.fullScreen) }
    // Only while it is not on the screen, so an open window never jumps. Hidden with the app counts as not there.
    func place() {
        guard !isVisible || NSApp.isHidden, !macOSPlaces else { return }
        let full = WindowPlace.size ?? usual
        WindowPlace.open(self,full,least:Self.least)
        placed = (frame.size,full)
    }
    // A display came, went or changed. A window that is not open is placed when it opens.
    func displaysChanged() {
        guard isVisible, !macOSPlaces else { return }
        // A size that somebody gave it since, also through macOS's own tiling, is its size now.
        let full = placed.flatMap { $0.size == frame.size ? $0.full : nil } ?? frame.size
        WindowPlace.keep(self,full,least:Self.least)
        placed = (frame.size,full)
    }
    // macOS reports Zoom, and any animated change of size, as a live resize too. No mouse button is down when those start.
    private var start: NSRect?
    func resizeStarts() { start = WindowPlace.pressed() ? frame : nil }
    // The person let go of an edge or a corner: the side they dragged is theirs, the other one stays as it was remembered.
    func resizeEnds() {
        defer { start = nil }
        guard let start, !styleMask.contains(.fullScreen),
              let size = Placement.chosen(from:start,to:frame,full:WindowPlace.size ?? usual,least:Self.least) else { return }
        WindowPlace.size = size
        placed = (frame.size,size)
    }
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
    override func viewWillStartLiveResize() { super.viewWillStartLiveResize(); (window as? SafeWindow)?.resizeStarts() }
    override func viewDidEndLiveResize() { super.viewDidEndLiveResize(); (window as? SafeWindow)?.resizeEnds() }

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
            // A card or a share, dropped from Finder: opened, not kept as a file.
            if [ShareRules.shareExtension,ShareRules.cardExtension].contains(file.pathExtension.lowercased()) { desk.model.receive(file); return true }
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
    // Its picture may come minutes later, and macOS does not say when it was asked for. So the last menu that offered one counts
    // (CameraMenu): was that in an earlier opening of the vault, nothing that comes goes in.
    func readSelection(from board: NSPasteboard) -> Bool {
        if let camera = desk.camera, !camera.answer(model,{}) { return false }
        return desk.usualTarget.map { take(board,$0) } ?? false
    }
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
