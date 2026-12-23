import AppKit

// When the app covers and when it locks.
//
// Locked at once: the Mac sleeps, its screen locks, turns off or shows the screen saver, another person
// takes it over, and the window is closed, put into the Dock or hidden. That is leaving on a desk.
// Only covered: another app is in front. At a desk one value after the other goes into a form somewhere
// else, and a finger for each of them would end in an app that is left open. One click brings it back.
// Locked as well: three minutes without use, also while another app is in front. A click, a key, a scroll or a
// movement is use, and so is a step at work (AppModel.stepRuns: a Touch ID question, iCloud, a file panel).
// A lock closes Settings with what it held. Another app that stays in front for a second, with no step at work, closes
// the page of Settings in front and what it held; the Settings list stays (AppModel.clickedAway). The
// second is for Touch ID's own dialog, which can take the front for a moment.
@MainActor final class Watch: NSObject {
    // Posted by the system for this app.
    static let workspace: [Notification.Name] = [
        NSWorkspace.willSleepNotification,NSWorkspace.screensDidSleepNotification,NSWorkspace.sessionDidResignActiveNotification]
    // Posted by the login window for every app on the Mac.
    static let distributed: [Notification.Name] = [
        Notification.Name("com.apple.screenIsLocked"),Notification.Name("com.apple.screensaver.didstart")]
    private let desk: Desk, centers: [NotificationCenter]
    private var model: AppModel { desk.model }
    private var last: Date, timer: Timer?, events: Any?
    var inFront: () -> Bool = { NSApp.isActive }
    var awayWait: TimeInterval = 1          // seconds another app stays in front before Settings' page closes; tests set less
    private var awayTurn = 0

    init(_ desk: Desk,workspace: NotificationCenter,everybody: NotificationCenter) {
        self.desk = desk
        centers = [workspace,everybody]
        last = desk.model.now()
        super.init()
        for name in Self.workspace { workspace.addObserver(self,selector:#selector(gone(_:)),name:name,object:nil) }
        for name in Self.distributed {
            // Asked for at once, because such a notification waits while the app is in the background.
            if let center = everybody as? DistributedNotificationCenter { center.addObserver(self,selector:#selector(gone(_:)),name:name,object:nil,suspensionBehavior:.deliverImmediately) }
            else { everybody.addObserver(self,selector:#selector(gone(_:)),name:name,object:nil) }
        }
        model.touched()
    }
    // Every key, click and movement in the app counts as use.
    func start() {
        events = NSEvent.addLocalMonitorForEvents(matching:[.keyDown,.leftMouseDown,.rightMouseDown,.leftMouseDragged,.scrollWheel,.mouseMoved,.magnify]) { [weak self] event in
            MainActor.assumeIsolated { self?.used() }
            return event
        }
        let timer = Timer(timeInterval:5,repeats:true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(timer,forMode:.common)
        self.timer = timer
    }
    func stop() {
        timer?.invalidate()
        awayTurn += 1
        if let events = events { NSEvent.removeMonitor(events) }
        for center in centers { center.removeObserver(self) }
    }

    @objc private func gone(_ note: Notification) { MainActor.assumeIsolated { screenGone() } }
    // Nobody asked to open anything when the Mac wakes up, so the lock screen waits for a click.
    private func screenGone() {
        model.moved(to:.inactive)
        model.lock()
    }
    // Left on purpose. Coming back asks for the finger by itself.
    func left() { model.moved(to:.background) }
    func otherAppInFront() {
        model.moved(to:.inactive)
        checkAwayLater()
    }
    // Only the newest check counts: coming back or a new click-away ends the one before.
    private func checkAwayLater() {
        awayTurn += 1
        let mine = awayTurn, wait = awayWait
        Task { [weak self] in
            try? await Task.sleep(for:.seconds(wait))
            guard let self, self.awayTurn == mine else { return }
            self.checkAway()
        }
    }
    // A second later: still another app in front, and no step at work. A step at work is checked again a second after.
    private func checkAway() {
        guard !inFront() else { return }
        if model.stepRuns { checkAwayLater(); return }
        model.clickedAway()
    }
    func back() {
        awayTurn += 1
        // First the minutes: what is over stays closed, however the window comes back.
        if model.isOpen, overdue { left() }
        used()
        model.moved(to:.active)
    }
    // After the Mac was locked the app can be in front without having been away.
    func used() {
        guard !overdue || !model.isOpen else { return }
        last = model.now()
        if model.covered, inFront(), model.phase != .starting { model.moved(to:.active) }
        model.touched()
    }
    // The answer to Touch ID is no event of this app, and it can come long after the last one.
    private var overdue: Bool { [last,model.entered].allSatisfy { abs(model.now().timeIntervalSince($0)) >= LockPolicy.idle } }
    func tick() {
        model.tickPin()             // a wait for the Access PIN ends by itself
        guard model.isOpen || model.asksBackupPassword else { return }
        if model.stepRuns { last = model.now() }        // a step at work is use
        if !overdue { model.watchCloud(); return }           // also behind another app: what was added on the phone should be here
        if model.covered { left() } else { model.lock() }
    }
}
