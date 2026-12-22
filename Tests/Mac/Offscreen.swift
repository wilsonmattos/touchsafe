import AppKit
import SwiftUI

// A window of the Mac app that is never shown, with invented cards.
@MainActor final class Offscreen {
    let desk: Desk, window: SafeWindow, watch: Watch
    let workspace = NotificationCenter(), everybody = NotificationCenter()      // the real ones would reach other apps
    var copied: [String] = []
    var model: AppModel { desk.model }
    @MainActor final class Clock { var now = Date(timeIntervalSince1970:1_792_000_000) }
    let clock = Clock()

    init(_ scenario: DemoScenario = .mixed,_ size: NSSize = NSSize(width:1120,height:760),look: Look = .light,opens: Bool = true,sky: DemoSky = .none,pin: Bool = false) async {
        Device.now = .mac
        Demo.asTouch()
        UserDefaults.standard.set(sky.rawValue,forKey:"icloud"); UserDefaults.standard.set(true,forKey:"cloudOffered"); UserDefaults.standard.set(pin,forKey:"pin")
        final class Box { var put: (String) -> Void = { _ in } }
        let box = Box()
        var phone = PhoneActions()
        phone.copy = { text,_ in box.put(text) }
        // Decrypted files lie in a folder of this run, as in TouchSafe's own temporary folder on a Mac.
        let scratch = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("scratch-\(UUID().uuidString)",isDirectory:true)
        try? FileManager.default.createDirectory(at:scratch,withIntermediateDirectories:true)
        phone.scratch = { scratch }; phone.eraseLeftovers = { Leftovers.erase(in:scratch) }
        let model = AppModel(.demo(scenario),phone:phone)
        model.look = look
        model.now = { [clock] in clock.now }
        desk = Desk(model)
        window = SafeWindow(desk,size:size)
        watch = Watch(desk,workspace:workspace,everybody:everybody)
        watch.inFront = { true }
        box.put = { [weak self] in self?.copied.append($0) }
        window.setContentSize(size)
        await model.start()
        model.moved(to:.active)
        if opens { await until("open") { model.isOpen } }
        await settle()
    }
    func until(_ what: String,seconds: Double = 60,_ done: () -> Bool) async {
        let end = ContinuousClock.now+(.seconds(seconds))       // this Mac can be busy with other work
        while !done(), ContinuousClock.now < end { try? await Task.sleep(for:.milliseconds(10)) }
        if !done() { print("       waited in vain for: \(what)") }
    }
    func draw() -> NSBitmapImageRep {
        let whole = window.contentView!.superview!
        whole.layoutSubtreeIfNeeded()
        let page = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(whole.bounds.width*2),pixelsHigh:Int(whole.bounds.height*2),bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,
                                    colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        page.size = whole.bounds.size
        window.effectiveAppearance.performAsCurrentDrawingAppearance { whole.cacheDisplay(in:whole.bounds,to:page) }
        return page
    }
    // The real pictures of the open page, which take a moment to open
    var waitsForPictures: Bool {
        guard model.isOpen, !model.showsCover, let id = model.path.last, let item = model.item(id) else { return false }
        // In a small window, or with large text, the others are further down and come when somebody goes there.
        let seen = window.contentLayoutRect.width < 1000 || TextSize.now.step > 1 ? [item.front].compactMap { $0 } : Array(item.photos.prefix(2))
        return seen.contains { model.preview($0.id,Previews.page) == nil }
    }
    // Until two drawings in a row are the same.
    @discardableResult func settle() async -> NSBitmapImageRep {
        var last = draw()
        for _ in 0..<60 {
            try? await Task.sleep(for:.milliseconds(40))
            let next = draw()
            if next.bitmapData.map({ a in last.bitmapData.map { memcmp(a,$0,next.bytesPerRow*next.pixelsHigh) == 0 } }) == true { return next }
            last = next
        }
        return last
    }
    func key(_ text: String,_ code: UInt16 = 0,_ with: NSEvent.ModifierFlags = []) {
        window.sendEvent(NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:with,timestamp:0,windowNumber:window.windowNumber,context:nil,characters:text,charactersIgnoringModifiers:text,isARepeat:false,keyCode:code)!)
    }
    // What VoiceOver finds in the window: each thing with its words, the buttons to press among them. Nothing in Swift's own
    // protocol names SwiftUI's nodes, so they are asked by name.
    func spoken() -> [(role: String,label: String,node: NSObject)] {
        NSApp.accessibilitySetValue(true,forAttribute:NSAccessibility.Attribute(rawValue:"AXEnhancedUserInterface"))
        func ask(_ node: NSObject,_ what: String) -> Any? { node.responds(to:NSSelectorFromString(what)) ? node.value(forKey:what) : nil }
        var found: [(role: String,label: String,node: NSObject)] = []
        func walk(_ node: NSObject,_ depth: Int) {
            guard depth < 60 else { return }
            let label = ask(node,"accessibilityLabel") as? String ?? "", value = ask(node,"accessibilityValue") as? String ?? ""
            found.append((ask(node,"accessibilityRole") as? String ?? "",label.isEmpty ? value : label,node))
            for child in ask(node,"accessibilityChildren") as? [NSObject] ?? [] { walk(child,depth+1) }
        }
        walk(window.contentView!,0)
        return found
    }
    func says(_ words: String) -> Bool { spoken().contains { $0.label.contains(words) } }
    // The one button with this name, pressed as VoiceOver does: its own action runs. Without a pointer, and without a window on the screen.
    func press(_ name: String) async throws {
        await turn()
        var all = spoken(), named = all.filter { $0.role == "AXButton" && $0.label == name }
        for _ in 0..<100 where named.isEmpty { await turn(); all = spoken(); named = all.filter { $0.role == "AXButton" && $0.label == name } }
        try expect(named.count == 1,"\(named.count) buttons are called \(name), among \(all.filter { $0.role == "AXButton" }.map(\.label))")
        let way = NSSelectorFromString("accessibilityPerformPress")
        guard let node = named.first?.node, node.responds(to:way) else { throw Failed(message:"\(name) cannot be pressed") }
        typealias Press = @convention(c) (NSObject,Selector) -> Bool
        try expect(unsafeBitCast(node.method(for:way),to:Press.self)(node,way),"\(name) did not take the press")
        await turn()
    }
    // What just changed is on the page, without drawing it into a picture as settle does, which takes far longer.
    func turn() async { for _ in 0..<3 { try? await Task.sleep(for:.milliseconds(10)); window.contentView!.superview!.layoutSubtreeIfNeeded() } }
    func close() { watch.stop(); model.lock(); window.contentView = nil; Updates.updater = nil }
}

// The updater of a released copy, without Sparkle and without the network.
@MainActor final class StandInUpdater: Updater {
    var found: String? { didSet { Updates.show() } }
    var savedChecks = true          // as Mac/Info.plist sets them for a new copy
    var savedInstalls = false
    var asked = 0
    func check() { asked += 1 }
}
// AirDrop, Messages, Mail and the save panel, without any of them: nothing opens on the screen and nothing leaves. In place for
// every test (MacCheck.main), so no button can reach the real ones.
@MainActor enum StandInWays {
    struct Sent { let way: NSSharingService.Name, items: [Any], window: NSWindow?, service: NSSharingService
        @MainActor func shared() { service.delegate?.sharingService?(service,didShareItems:items) }
        @MainActor func canceled() { service.delegate?.sharingService?(service,didFailToShareItems:items,error:CocoaError(.userCancelled)) }
    }
    static var sent: [Sent] = []
    // The save panel that is open: what it was asked, its answer, and how often one was told to close.
    static var file: URL?, note = "", page: NSWindow?, answer: (@MainActor (URL?) -> Void)?, asked = 0, closed = 0
    static func place() {
        HandOff.can = { _,_ in true }
        HandOff.perform = { service,way,items in
            var scope = NSSharingService.SharingContentScope.item
            sent.append(Sent(way:way,items:items,window:service.delegate?.sharingService?(service,sourceWindowForShareItems:items,sharingContentScope:&scope),service:service))
        }
        FileSave.ask = { file,note,page,chosen in
            (self.file,self.note,self.page,answer) = (file,note,page,chosen)
            asked += 1
            return { closed += 1; chosen(nil) }        // as the real one: closing it answers "nothing"
        }
    }
}
extension Demo { static func asTouch() { UserDefaults.standard.set(true,forKey:"touch") } }

// A test that waits for good must fail, not hang: 5 minutes for each, however many there are, and 25 for the whole run. A
// hosted Mac is several times slower than a desk's, and GitHub ends the job after 60.
final class TimeLimit: @unchecked Sendable {
    static let each = 300.0, whole = 1500.0
    private let lock = NSLock()
    private var name = "the start", since = ProcessInfo.processInfo.systemUptime
    @MainActor static func start() {
        let limit = TimeLimit(), began = limit.since
        Checks.begins = { name in limit.lock.withLock { (limit.name,limit.since) = (name,ProcessInfo.processInfo.systemUptime) } }
        Thread.detachNewThread {
            while true {
                Thread.sleep(forTimeInterval:1)
                let (name,since) = limit.lock.withLock { (limit.name,limit.since) }
                if let words = over(name,since:since,began:began,now:ProcessInfo.processInfo.systemUptime) { print("FAILED \(words)"); fflush(stdout); exit(1) }
            }
        }
    }
    static func over(_ name: String,since: Double,began: Double,now: Double) -> String? {
        now-since > each ? "a test did not finish in 5 minutes: \(name)" : now-began > whole ? "the tests did not finish in 25 minutes" : nil
    }
}

@main enum MacCheck {
    @MainActor static func main() async {
        NSApplication.shared.setActivationPolicy(.prohibited)       // no icon in the Dock, and no window can come to the front
        TimeLimit.start()
        StandInWays.place()
        // One made-up display, and no mouse or keys: no test asks for the real ones.
        WindowPlace.screens = { [ScreenArea(frame:CGRect(x:0,y:0,width:1512,height:982),visible:CGRect(x:0,y:53,width:1512,height:896))] }
        WindowPlace.mouse = { .zero }; WindowPlace.pressed = { false }; WindowPlace.typing = { .zero }; WindowPlace.sinceKey = { 0 }; WindowPlace.sinceClick = { 0 }
        let words = Array(CommandLine.arguments.dropFirst())
        if words.first == "pictures", words.count >= 2 { await Pictures.take(URL(fileURLWithPath:words[1]),only:words.dropFirst(2).first); exit(0) }
        await MacTests.run()
        print("\(Checks.passed) passed, \(Checks.failed) failed")
        exit(Checks.failed == 0 && Checks.passed > 0 ? 0 : 1)
    }
}
