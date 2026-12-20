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
    func until(_ what: String,_ done: () -> Bool) async {
        let end = ContinuousClock.now+(.seconds(60))        // this Mac can be busy with other work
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
extension Demo { static func asTouch() { UserDefaults.standard.set(true,forKey:"touch") } }

@main enum MacCheck {
    @MainActor static func main() async {
        NSApplication.shared.setActivationPolicy(.prohibited)       // no icon in the Dock, and no window can come to the front
        Thread.detachNewThread { Thread.sleep(forTimeInterval:300); print("FAILED a test did not finish in 5 minutes"); exit(1) }
        let words = Array(CommandLine.arguments.dropFirst())
        if words.first == "pictures", words.count >= 2 { await Pictures.take(URL(fileURLWithPath:words[1]),only:words.dropFirst(2).first); exit(0) }
        await MacTests.run()
        print("\(Checks.passed) passed, \(Checks.failed) failed")
        exit(Checks.failed == 0 && Checks.passed > 0 ? 0 : 1)
    }
}
