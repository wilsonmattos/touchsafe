import AppKit
import SwiftUI

// A window of the Mac app that is never shown, with invented cards.
@MainActor final class Offscreen {
    let desk: Desk, window: SafeWindow, watch: Watch
    let workspace = NotificationCenter(), everybody = NotificationCenter()      // the real ones would reach other apps
    var copied: [String] = []
    @MainActor final class Works { var count = 0 }
    let works = Works()             // what quitting would wait for (PhoneActions.keepRunning)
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
        phone.copyPicture = { _ in box.put("picture") }
        phone.keepRunning = { [works] _ in works.count += 1; return { works.count -= 1 } }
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
    // The share menu that opens by itself, or with the button. nil closes nothing: a test says what is chosen.
    func menu(_ what: String,after count: Int) async throws -> StandInWays.Menu {
        await until("the menu of \(what)") { StandInWays.menus.count > count }
        guard StandInWays.menus.count == count+1, let menu = StandInWays.menu else { throw Failed(message:"\(what): \(StandInWays.menus.count-count) menus") }
        return menu
    }
    // One way in the menu that is open, or in one opened with the button.
    @discardableResult func choose(_ title: String) async throws -> StandInWays.Sent {
        await turn()
        if StandInWays.menu == nil { try await press(PeopleWords.chooseWay) }
        guard let menu = StandInWays.menu else { throw Failed(message:"no share menu for \(title)") }
        let sent = try menu.choose(title); await turn()
        return sent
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
// The system's share menu and the save panel, without any of them: nothing opens on the screen and nothing leaves. In place for
// every test (MacCheck.main), so no button can reach the real ones.
@MainActor enum StandInWays {
    // One opening of the menu. The ways of the system are real services that are never performed.
    @MainActor final class Menu {
        let items: [Any], delegate: any NSSharingServicePickerDelegate, view: NSView, picker: NSSharingServicePicker
        var closed = false
        // As if macOS brought a Copy of its own.
        static let system: [NSSharingService.Name] = [.sendViaAirDrop,.composeMessage,.composeEmail,.addToIPhoto]
        let ways: [NSSharingService], its: [NSSharingService]
        init(_ items: [Any],_ delegate: any NSSharingServicePickerDelegate,_ view: NSView) {
            (self.items,self.delegate,self.view,picker) = (items,delegate,view,NSSharingServicePicker(items:items))
            its = Self.system.compactMap(NSSharingService.init(named:))+[NSSharingService(title:"Copy",image:NSImage(),alternateImage:nil) {}]
            ways = delegate.sharingServicePicker?(picker,sharingServicesForItems:items,proposedSharingServices:its) ?? its
        }
        var titles: [String] { ways.map(\.title) }
        // Chosen: a way of the app's own begins, one of the system is only told of.
        @discardableResult func choose(_ title: String) throws -> Sent {
            guard let way = ways.first(where:{ $0.title == title }) else { throw Failed(message:"no way \(title) in \(titles)") }
            way.delegate = delegate.sharingServicePicker?(picker,delegateFor:way)
            closed = true
            delegate.sharingServicePicker?(picker,didChoose:way)
            if !its.contains(way) { way.perform(withItems:items) }           // only runs the handler of the app
            return Sent(service:way,items:items)
        }
        func dismiss() { closed = true; delegate.sharingServicePicker?(picker,didChoose:nil) }
    }
    @MainActor struct Sent { let service: NSSharingService, items: [Any]
        func shared() { service.delegate?.sharingService?(service,didShareItems:items) }
        func canceled() { service.delegate?.sharingService?(service,didFailToShareItems:items,error:CocoaError(.userCancelled)) }
        var window: NSWindow? { var scope = NSSharingService.SharingContentScope.item; return service.delegate?.sharingService?(service,sourceWindowForShareItems:items,sharingContentScope:&scope) }
    }
    static var menus: [Menu] = []
    static var opened: (@MainActor () -> Void)?             // what happens the moment the next menu opens, before anything is drawn again
    static var menu: Menu? { menus.last.flatMap { $0.closed ? nil : $0 } }
    // The save panel that is open: what it was asked, its answer, and how often one was told to close.
    static var file: URL?, note = "", page: NSWindow?, answer: (@MainActor (URL?) -> Void)?, asked = 0, closed = 0
    // A panel for choosing or saving (Desk.ask): its answer, and how many were opened.
    static var pick: (@MainActor (URL?) -> Void)?, picks = 0
    static func place() {
        Desk.show = { _,answer in pick = answer; picks += 1; return nil }
        HandOff.menu = { items,delegate,view in
            let menu = Menu(items,delegate,view); menus.append(menu)
            if let act = opened { opened = nil; act() }
            return { menu.closed = true }
        }
        FileSave.ask = { file,note,page,chosen in
            (self.file,self.note,self.page,answer) = (file,note,page,chosen)
            asked += 1
            return { closed += 1; chosen(nil) }        // as the real one: closing it answers "nothing"
        }
    }
}
extension Demo { static func asTouch() { UserDefaults.standard.set(true,forKey:"touch") } }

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
