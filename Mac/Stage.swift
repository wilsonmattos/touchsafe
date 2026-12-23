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
        for name in [NSWindow.didMoveNotification,NSWindow.didResizeNotification] { NotificationCenter.default.addObserver(self,selector:#selector(framed),name:name,object:self) }
    }
    override func sendEvent(_ event: NSEvent) { if !desk.key(event) { super.sendEvent(event) } }
    // With the keys on nothing in the window, macOS asks the window itself who takes the picture of a nearby iPhone.
    override func validRequestor(forSendType send: NSPasteboard.PasteboardType?,returnType: NSPasteboard.PasteboardType?) -> Any? {
        stage.takes(returnType) ? stage : super.validRequestor(forSendType:send,returnType:returnType)
    }

    // Every way of opening it comes here, after WindowPlace was asked for the screen: the start, the Dock, the Window menu, a
    // file. One in the Dock comes back as macOS does it.
    func open() {
        if isMiniaturized { deminiaturize(nil) } else { place() }
        makeKeyAndOrderFront(nil)
    }
    // Where it was put here, the size it has where there is room, and where it was before a display made it smaller.
    private var placed: (frame: NSRect,full: NSSize,home: NSRect?)?
    // The frame it had while the displays were as they are known here. When one goes or changes, macOS fits the window by itself
    // before it tells the app, and what it makes of the size is nobody's choice.
    private var known: [NSRect] = [], last = NSRect.zero
    private var displays: [NSRect] { WindowPlace.screens().map(\.frame) }          // without the Dock, which can come and go
    private func remember() { (known,last) = (displays,frame) }
    // Called for every move and every change of size.
    @objc func framed() { if !macOSPlaces, displays == known { last = frame } }
    private var wholeScreen = false     // from the moment it begins to go to full screen until it is back
    private var macOSPlaces: Bool { isMiniaturized || wholeScreen || styleMask.contains(.fullScreen) }
    func goesFull() { wholeScreen = true }
    // Only while it is not on the screen, so an open window never jumps. Hidden with the app counts as not there.
    func place() {
        guard !isVisible || NSApp.isHidden, !macOSPlaces else { return }
        let full = WindowPlace.size ?? usual
        WindowPlace.open(self,full,least:Self.least)
        placed = (frame,full,nil)
        remember()
    }
    // A display came, went or changed. A window that is not open is placed when it opens.
    func displaysChanged() {
        guard isVisible, !macOSPlaces else { return }
        // A size that somebody gave it since, also through macOS's own tiling, is its size now. Moved since, it stays there.
        let full = placed.flatMap { $0.frame.size == last.size ? $0.full : nil } ?? last.size
        let home = placed.flatMap { $0.frame == last ? $0.home : nil } ?? (last.size == full ? last : nil)
        WindowPlace.keep(self,full,home:home,least:Self.least)
        placed = (frame,full,home)
        remember()
    }
    // From the Dock or from full screen, where macOS places it: only when the displays changed meanwhile there is something to do.
    func comesBack() {
        wholeScreen = false
        if displays == known { framed() } else { displaysChanged() }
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
        placed = (frame,size,nil)
        remember()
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
        if !needed, desk.dropped != nil { DispatchQueue.main.async { [desk] in desk.tellDropped() } }
        if !needed, desk.front == .nothing {DispatchQueue.main.async { [desk] in desk.find(selecting:false) } }     // ready to type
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
        if let file = Self.file(on:board), [ShareRules.shareExtension,ShareRules.cardExtension].contains(file.pathExtension.lowercased()) {
            desk.model.receive(file)            // a card or a share, dropped from Finder: opened, not kept as a file
            return true
        }
        if let read = Self.reads(board) {
            Task { await desk.take(target,read) }
            return true
        }
        if board.availableType(from:Self.promises) != nil {
            model.notice = Notice(title:"This picture cannot be dropped here",text:"The other app would have to write it to a file first. Copy it there, then choose Paste here.")
        }
        return false
    }

    private static func file(on board: NSPasteboard) -> URL? { (board.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL])?.first }
    // The data is taken from the board now, a file is read later.
    private static func reads(_ board: NSPasteboard) -> (@Sendable () async throws -> Arriving)? {
        if let file = file(on:board) { return { try Incoming.any(file) } }
        if let type = board.availableType(from:pictures), let data = board.data(forType:type) { return { .picture(try Incoming.checked(data)) } }
        return nil
    }
    // Scan Documents on a nearby iPhone can bring a PDF.
    private static func scan(_ board: NSPasteboard) -> (@Sendable () async throws -> Arriving)? {
        guard let data = board.data(forType:.init(UTType.pdf.identifier)) else { return nil }
        return {
            guard data.count <= PhotoStore.fileLimit else { throw Incoming.Trouble(Files.tooLarge) }
            return .file(.file(data,name:"Scan.pdf",type:UTType.pdf.identifier))
        }
    }

    // A nearby iPhone. macOS fills the menu item and hands the picture over here. It asks for a taker in the menu, and again when
    // the picture is here: also then there is one, or macOS would show an error of its own, even over the lock screen.
    func takes(_ type: NSPasteboard.PasteboardType?) -> Bool { type.map { NSImage.imageTypes.contains($0.rawValue) } == true && (desk.usualTarget != nil || desk.asks.waits) }
    override func validRequestor(forSendType send: NSPasteboard.PasteboardType?,returnType: NSPasteboard.PasteboardType?) -> Any? {
        takes(returnType) ? self : super.validRequestor(forSendType:send,returnType:returnType)
    }
    // Its picture may come minutes later. It goes where it was asked for, or nowhere, and then the page says so (Desk.bring).
    func readSelection(from board: NSPasteboard) -> Bool {
        let ask = desk.asks.answered()
        guard let read = Self.reads(board) ?? Self.scan(board) else { return false }
        desk.bring(to:ask?.place,askedIn:ask?.asked ?? SystemPanel(model),.picture,read)
        return true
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
