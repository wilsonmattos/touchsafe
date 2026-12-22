import AppKit
import SwiftUI

// What the menu and Settings need to know about updates. Only released copies have an updater. A build
// from source leaves it out, together with the framework it uses, because an update is signed for the
// released app, so neither the menu nor Settings mention one there.
@MainActor protocol Updater: AnyObject {
    var found: String? { get }          // a version that waits for the person
    var savedChecks: Bool { get set }   // as kept by the updater, without the rule between the two
    var savedInstalls: Bool { get set }
    func check()                        // asked for by the person, so it always ends in an answer
}
extension Updater {
    // Off means that the app asks for nothing by itself, so it cannot install by itself either. That
    // switch goes off too, and stays off until somebody turns it on again.
    var checks: Bool {
        get { savedChecks }
        set { if !newValue { savedInstalls = false }; savedChecks = newValue }
    }
    var installs: Bool {
        get { savedChecks && savedInstalls }
        set { savedInstalls = newValue && savedChecks }
    }
}

@MainActor enum Updates {
    static var updater: Updater? { didSet { show() } }
    // Called by the app once, before its menus are made. Never by the second run that clears the clipboard.
    static func start(_ desk: Desk) {
        #if UPDATER
        let made = SparkleUpdater(desk)
        updater = made
        made.start()
        #endif
    }
    // The line in the TouchSafe menu.
    static func title(_ found: String?) -> String { found.map { "Update to \($0)\u{2026}" } ?? "Check for Updates\u{2026}" }
    // Quiet on purpose: a found version only puts a badge on the icon in the Dock, as macOS does for its
    // own updates, and changes that line.
    static func show() { NSApp?.dockTile.badgeLabel = updater?.found == nil ? nil : "1" }
}

// In Settings, only when there is an updater.
struct UpdateRows: View {
    let signs: CGFloat
    @State private var checks = false
    @State private var installs = false
    var body: some View {
        if let updater = Updates.updater {
            Text("Updates").sectionTitle()
            VStack(spacing:0) {
                switchRow("Check for updates automatically","Once a day, from GitHub. Sends nothing about you or your items.","arrow.triangle.2.circlepath",on:checks) {
                    updater.checks = !checks; read()
                }
                Hairline().padding(.leading,30+signs)
                switchRow("Install updates automatically",checks ? "Waits until you are away from your Mac. When off, TouchSafe asks first." : "Turn on checking for updates first.","arrow.down.circle",on:installs,can:checks) {
                    updater.installs = !installs; read()
                }
                Hairline().padding(.leading,30+signs)
                Button { updater.check() } label: {
                    HStack(spacing:14) {
                        Image(systemName:"arrow.clockwise").font(.title3.weight(.medium)).foregroundStyle(Theme.accent).frame(width:signs)
                        Text("Check Now").font(.title3).foregroundStyle(Theme.accent).frame(maxWidth:.infinity,alignment:.leading)
                    }
                    .padding(.horizontal,16).padding(.vertical,10).frame(minHeight:Metrics.button)
                }
                .buttonStyle(RowStyle())
                .accessibilityLabel("Check Now")
            }
            .slab()
            .onAppear(perform:read)
            // Sparkle's own window has a box for installing by itself, so both are read again when this window is back.
            .onReceive(NotificationCenter.default.publisher(for:NSWindow.didBecomeKeyNotification)) { _ in read() }
        }
    }
    private func read() {
        checks = Updates.updater?.checks ?? false
        installs = Updates.updater?.installs ?? false
    }
    // The whole row is the target.
    private func switchRow(_ title: String,_ words: String,_ symbol: String,on: Bool,can: Bool = true,_ flip: @escaping () -> Void) -> some View {
        Button(action:flip) {
            HStack(spacing:14) {
                Image(systemName:symbol).font(.title3.weight(.medium)).foregroundStyle(Theme.accent).frame(width:signs)
                VStack(alignment:.leading,spacing:2) {
                    Text(title).font(.title3).foregroundStyle(Theme.ink)
                    Text(words).font(.body).foregroundStyle(Theme.soft).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                }
                .frame(maxWidth:.infinity,alignment:.leading)
                Switch(on:on).opacity(can ? 1 : 0.45)
            }
            .padding(.horizontal,16).padding(.vertical,10).frame(minHeight:Metrics.row)
        }
        .buttonStyle(RowStyle())
        .disabled(!can)
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(title).accessibilityHint(words).accessibilityValue(on ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }
}

// Drawn here, because the system's switch is small for an unsteady hand.
private struct Switch: View {
    let on: Bool
    var body: some View {
        Capsule().fill(on ? Theme.fill : Theme.faint)
            .frame(width:50,height:30)
            .overlay(alignment:on ? .trailing : .leading) { Circle().fill(.white).padding(3) }
            .accessibilityHidden(true)
    }
}

#if UPDATER
import Darwin
import Sparkle

// Other processes of this same app: the second run that clears a copied value. The installer asks
// every copy of the app to quit, so it has to wait.
enum OtherCopies {
    static func running() -> Bool {
        guard let mine = path(getpid()) else { return false }
        var ids = [pid_t](repeating:0,count:Int(proc_listallpids(nil,0))+64)
        let count = Int(proc_listallpids(&ids,Int32(ids.count*MemoryLayout<pid_t>.stride)))
        return ids.prefix(max(0,count)).contains { $0 > 0 && $0 != getpid() && path($0) == mine }
    }
    private static func path(_ id: pid_t) -> String? {
        var buffer = [CChar](repeating:0,count:4*Int(MAXPATHLEN))
        return proc_pidpath(id,&buffer,UInt32(buffer.count)) > 0 ? String(cString:buffer) : nil
    }
}

// An update found by the daily check shows only as a line in the menu and a badge in the Dock.
// Whatever opens a window or replaces the app waits for the right moment.
@MainActor final class SparkleUpdater: NSObject, Updater, SPUUpdaterDelegate, @preconcurrency SPUStandardUserDriverDelegate {
    private unowned let desk: Desk
    private var sparkle: SPUUpdater!
    private var problem: Error?
    private var waiting: [(ready: () -> Bool,run: () -> Void)] = []
    private var timer: Timer?
    // Downloaded by itself, and waiting until nobody is at the Mac.
    private var install: (() -> Void)?
    private(set) var found: String? { didSet { Updates.show() } }
    // Two minutes without a key or the mouse before an update installs by itself.
    var away: () -> Bool = { CGEventSource.secondsSinceLastEventType(.combinedSessionState,eventType:CGEventType(rawValue:~0)!) >= 120 }

    init(_ desk: Desk) {
        self.desk = desk
        super.init()
        let windows = PatientDriver(hostBundle:.main,delegate:self)
        windows.updater = self
        sparkle = SPUUpdater(hostBundle:.main,applicationBundle:.main,userDriver:windows,delegate:self)
    }
    func start() {
        // GitHub sees the request and the address it comes from. Nothing else: no version, no
        // language, and no cookie that would tie one day's request to the next.
        HTTPCookieStorage.shared.cookieAcceptPolicy = .never
        sparkle.userAgentString = "TouchSafe"
        sparkle.httpHeaders = ["Accept-Language":"en"]
        do { try sparkle.start() } catch { problem = error }
    }
    var savedChecks: Bool {
        get { sparkle.automaticallyChecksForUpdates }
        set { sparkle.automaticallyChecksForUpdates = newValue }
    }
    var savedInstalls: Bool {
        get { sparkle.automaticallyDownloadsUpdates }
        set { sparkle.automaticallyDownloadsUpdates = newValue }
    }
    func check() {
        if let problem = problem { when(free) { Self.tell("TouchSafe cannot check for updates",problem.localizedDescription) }; return }
        when({ self.free() && (self.install != nil || self.sparkle.canCheckForUpdates) }) {
            guard let install = self.install, let version = self.found else { self.sparkle.checkForUpdates(); return }
            guard Self.ask("Install TouchSafe \(version) now?","It is already downloaded. TouchSafe closes and opens again, locked. Your items and settings stay.") else { return }
            self.when(self.calm,install)
        }
    }

    // MARK: The right moment

    // Nothing is being typed, saved, shared, exported or brought in, and no question of this app is open.
    func free() -> Bool {
        guard !held, NSApp.modalWindow == nil, desk.openPanel == nil, desk.model.backup.page == nil, desk.model.people.page == nil else { return false }
        switch desk.front {
        case .nothing, .cover, .notice, .settings: return true
        case .opening, .question, .sharing, .people, .viewer, .cloud, .form: return false
        }
    }
    // And nothing is still being sent, and no copied value is waiting to be cleared.
    func calm() -> Bool { free() && Unfinished.count == 0 && !OtherCopies.running() }
    // Runs it from the run loop, as every modal window here needs, and never inside an open one.
    func when(_ ready: @escaping () -> Bool,_ run: @escaping () -> Void) {
        waiting.append((ready,run))
        guard timer == nil else { return }
        let next = Timer(timeInterval:0.5,repeats:true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        next.tolerance = 0.2
        timer = next
        RunLoop.main.add(next,forMode:.default)
    }
    private func look() {
        guard let index = waiting.firstIndex(where:{ $0.ready() }) else { return }
        let next = waiting.remove(at:index)
        if waiting.isEmpty { timer?.invalidate(); timer = nil }
        next.run()
    }
    // From here until the app quits, no window of the updater opens. If it is still here after that,
    // the update did not go through.
    private var held = false
    private func hold() {
        held = true
        DispatchQueue.main.asyncAfter(deadline:.now()+30) { [weak self] in self?.release() }
    }
    fileprivate func release() { held = false }

    private static func tell(_ title: String,_ words: String) {
        let alert = NSAlert()
        alert.messageText = title; alert.informativeText = words
        alert.runModal()
    }
    private static func ask(_ title: String,_ words: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title; alert.informativeText = words
        alert.addButton(withTitle:"Install"); alert.addButton(withTitle:"Later")
        return alert.runModal() == .alertFirstButtonReturn
    }

    // MARK: Installing

    // The last question before the app is asked to quit, whoever started the update.
    func updater(_ updater: SPUUpdater,shouldPostponeRelaunchForUpdate item: SUAppcastItem,untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
        if calm() { hold(); return false }
        when(calm) { self.hold(); installHandler() }
        return true
    }
    // Installing automatically is on, and the update is downloaded and checked. It would wait until
    // the app quits, which it seldom does, because closing the window only locks it.
    func updater(_ updater: SPUUpdater,willInstallUpdateOnQuit item: SUAppcastItem,immediateInstallationBlock immediateInstallHandler: @escaping () -> Void) -> Bool {
        install = immediateInstallHandler
        found = item.displayVersionString
        when({ self.installs && self.away() && [.nothing,.cover].contains(self.desk.front) && self.calm() },immediateInstallHandler)
        return true
    }
    func updater(_ updater: SPUUpdater,didAbortWithError error: Error) {
        install = nil
        found = nil
        release()
    }

    // MARK: Found by the daily check

    var supportsGentleScheduledUpdateReminders: Bool { true }
    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem,andInImmediateFocus immediateFocus: Bool) -> Bool { false }
    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool,forUpdate update: SUAppcastItem,state: SPUUserUpdateState) {
        if !handleShowingUpdate { found = update.displayVersionString }
    }
    func standardUserDriverWillFinishUpdateSession() { found = nil }
}

// Sparkle's own windows, except that an answer never opens over a form, a question or a share, and
// the last question comes only when Install would work at once.
@MainActor private final class PatientDriver: SPUStandardUserDriver {
    weak var updater: SparkleUpdater?
    // Goes up when Sparkle gives up on an update, so an answer that was still waiting is dropped.
    private var round = 0
    private func show(_ ready: @escaping (SparkleUpdater) -> Bool,_ body: @escaping () -> Void) {
        let now = round
        updater?.when({ [weak self] in self?.updater.map(ready) ?? false }) { [weak self] in if self?.round == now { body() } }
    }
    override func showUpdateFound(with appcastItem: SUAppcastItem,state: SPUUserUpdateState,reply: @escaping (SPUUserUpdateChoice) -> Void) {
        guard state.userInitiated else { super.showUpdateFound(with:appcastItem,state:state,reply:reply); return }
        show({ $0.free() }) { super.showUpdateFound(with:appcastItem,state:state,reply:reply) }
    }
    override func showUpdateNotFoundWithError(_ error: Error,acknowledgement: @escaping () -> Void) {
        show({ $0.free() }) { super.showUpdateNotFoundWithError(error,acknowledgement:acknowledgement) }
    }
    override func showUpdaterError(_ error: Error,acknowledgement: @escaping () -> Void) {
        round += 1
        updater?.release()
        show({ $0.free() }) { super.showUpdaterError(error,acknowledgement:acknowledgement) }
    }
    override func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        show({ $0.calm() }) { super.showReady(toInstallAndRelaunch:reply) }
    }
    override func dismissUpdateInstallation() {
        round += 1
        super.dismissUpdateInstallation()
    }
}
#endif
