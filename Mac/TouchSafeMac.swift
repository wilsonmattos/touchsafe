import AppKit

@main @MainActor final class TouchSafeMac: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let desk: Desk, window: SafeWindow, watch: Watch, menus: Menus
    private var model: AppModel { desk.model }
    static func main() {
        if Clipboard.cleans(CommandLine.arguments) { return }
        Device.now = .mac                       // before anything has words
        Device.label = Host.current().localizedName     // the others list this Mac by its name
        let app = NSApplication.shared, me = TouchSafeMac()
        app.delegate = me
        app.setActivationPolicy(.regular)
        withExtendedLifetime(me) { app.run() }
    }
    private override init() {
        desk = Desk(AppModel(.current,phone:.live))
        window = SafeWindow(desk)
        watch = Watch(desk,workspace:NSWorkspace.shared.notificationCenter,everybody:DistributedNotificationCenter.default())
        menus = Menus(desk)
        super.init()
    }
    func applicationWillFinishLaunching(_ note: Notification) { WindowPlace.ask(typed:false); Updates.start(desk); NSApp.mainMenu = menus.bar() }
    func applicationDidFinishLaunching(_ note: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        window.delegate = self
        menus.open = { [weak self] in WindowPlace.ask(NSApp.currentEvent); self?.open() }
        desk.quit = { NSApp.terminate(nil) }
        watch.inFront = { [weak window] in NSApp.isActive && window?.isVisible == true && window?.isMiniaturized == false }
        watch.start()
        window.open()
        NSApp.activate()
        Task { await model.start() }
    }
    private func open() {
        window.open()
        NSApp.activate()
        if NSApp.isActive { watch.back() }
    }
    func applicationDidBecomeActive(_ note: Notification) { if window.isVisible, !window.isMiniaturized { watch.back() }; window.stage.show() }
    func applicationWillResignActive(_ note: Notification) { watch.otherAppInFront(); window.stage.show() }
    func applicationDidHide(_ note: Notification) { watch.left() }
    func applicationWillUnhide(_ note: Notification) { WindowPlace.askLatest(); window.place() }
    func applicationDidChangeScreenParameters(_ note: Notification) { window.displaysChanged() }
    func applicationShouldHandleReopen(_ app: NSApplication,hasVisibleWindows visible: Bool) -> Bool { if !visible { WindowPlace.askLatest(); open() }; return true }
    // Before macOS draws the small window of the Dock.
    func windowWillMiniaturize(_ note: Notification) { watch.left(); window.stage.show(); window.miniwindowImage = NSApp.applicationIconImage }
    func windowDidDeminiaturize(_ note: Notification) { window.comesBack(); if NSApp.isActive { watch.back() } }
    func windowWillEnterFullScreen(_ note: Notification) { window.goesFull() }
    func windowDidExitFullScreen(_ note: Notification) { window.comesBack() }
    func windowDidFailToEnterFullScreen(_ failed: NSWindow) { window.comesBack() }
    func windowWillClose(_ note: Notification) { watch.left() }
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { false }
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
    // Typed work is not lost by a slip of the hand, and a save is not cut off.
    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        if let form = model.form, form.hasWork, !form.saving {
            WindowPlace.askLatest()
            open()
            desk.leaving = .app
            return .terminateCancel
        }
        if model.form?.saving != true { model.lock() }
        guard Unfinished.count > 0 else { return .terminateNow }
        // Not longer than this: what is not sent now is sent the next time.
        let end = ContinuousClock.now+(.seconds(10))
        Task {
            while Unfinished.count > 0, ContinuousClock.now < end { try? await Task.sleep(for:.milliseconds(50)) }
            app.reply(toApplicationShouldTerminate:true)
        }
        return .terminateLater
    }
    func applicationWillTerminate(_ note: Notification) { watch.stop(); model.lock() }
    // A card or a share, from AirDrop, Finder or Mail: read where it lies and left there. It opens once the vault is open.
    func application(_ app: NSApplication,open urls: [URL]) {
        WindowPlace.ask(typed:false)
        open()
        for url in urls where [ShareRules.shareExtension,ShareRules.cardExtension].contains(url.pathExtension.lowercased()) { model.receive(url) }
    }
}
