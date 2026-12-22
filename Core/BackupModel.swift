import Foundation
import Observation

// Export and import, as the screens see them. Like every page of Settings, a page closes at the lock with everything it
// held: the typed File Password, the file to import, and a finished file that was not handed over yet (decided on
// 2026-12-21). So does a click-away on the Mac (AppModel.clickedAway) and closing Settings.
@MainActor @Observable final class BackupDesk {
    enum Page: Equatable { case export, importing }
    enum Stage: Equatable {
        case asking                         // for a password, or first for the file to import
        case fetching                       // the chosen file, which may still have to come from iCloud
        case working
        case ready(ExportReport)            // the file is finished and checked, and waits for a place
        case stored(ExportReport)
        case brought(Imported,titles: [String])
    }
    fileprivate(set) var page: Page?
    fileprivate(set) var stage = Stage.asking
    fileprivate(set) var fraction = 0.0
    fileprivate(set) var source: ExportSource?      // the file to import, still sealed
    fileprivate(set) var file: URL?                 // the finished export
    var password = ""
    var again = ""
    var shown = false
    var problem: String?
    fileprivate var work: Work?
    fileprivate(set) var confirming = false         // Face ID or Touch ID is asked before an export, once at a time
    var picking = false                             // the system's file panel is open on the page (the view sets it)
    var isWorking: Bool { stage == .working || stage == .fetching }

    // Ends the work. Until its last step that leaves nothing behind.
    fileprivate func stop() {
        work?.stop()
        work = nil
        if let file { try? FileManager.default.removeItem(at:file.deletingLastPathComponent()) }
        file = nil
    }
    // The lock, closing Settings, or a click-away: the page closes and nothing it held stays.
    func lock() { open(nil) }
    fileprivate func open(_ new: Page?) {
        stop()
        (page,stage,fraction,source,problem) = (new,.asking,0,nil,nil)
        (password,again,shown) = ("","",false)
    }
}

// Tells work on another thread whether to go on.
private final class Work: @unchecked Sendable {
    private let lock = NSLock()
    private var ended = false
    func stop() { lock.withLock { ended = true } }
    var goesOn: Bool { lock.withLock { !ended } }
}

extension AppModel {
    func openExport() { if isOpen { backup.open(.export) } }
    func openImport() { if isOpen { backup.open(.importing) } }
    func closeBackup() { backup.open(nil) }

    private func begin() -> (Work,Export.Progress) {
        let work = Work(), desk = backup
        (desk.work,desk.fraction,desk.problem,desk.shown) = (work,0,nil,false)
        return (work,{ fraction in
            // Work that runs is not a phone that somebody forgot.
            Task { @MainActor in if desk.work === work { desk.fraction = fraction; self.touched() } }
            return work.goesOn
        })
    }
    private func failed(_ error: Error) {
        backup.stage = .asking
        backup.problem = error is LockProblem ? "Nothing was changed. Try again." : error.localizedDescription
        phone.feel(.warning)
    }

    // Makes the file and checks it. Then it waits for a place. The file holds everything, so Face ID or Touch ID is
    // asked first, every time; a refusal leaves the page as it was, with what was typed.
    func makeExport() async {
        guard session != nil, backup.page == .export, backup.stage == .asking, !backup.confirming else { return }
        func problem() -> String? { items.isEmpty ? "There is nothing to export yet." : Export.problem(backup.password,backup.again) }
        backup.problem = problem()
        guard backup.problem == nil else { phone.feel(.warning); return }
        backup.confirming = true
        let yes = await confirm(.export,nothing:"Nothing was exported.")
        backup.confirming = false
        guard yes, let session = session, backup.page == .export, backup.stage == .asking else { return }
        backup.problem = problem()          // typed while the question was open
        guard backup.problem == nil else { phone.feel(.warning); return }
        let (work,progress) = begin(), done = phone.keepRunning("Export")
        defer { done() }
        backup.stage = .working
        let day = DateFormatter()
        (day.locale,day.dateFormat) = (Locale(identifier:"en_US_POSIX"),"yyyy-MM-dd")
        let file = phone.scratch().appendingPathComponent("Export-\(UUID().uuidString)",isDirectory:true)
            .appendingPathComponent("TouchSafe \(day.string(from:now())).\(Export.fileEnding)")
        do {
            let report = try await session.export(to:file,password:backup.password,progress)
            guard backup.work === work else { try? FileManager.default.removeItem(at:file.deletingLastPathComponent()); return }
            (backup.file,backup.stage) = (file,.ready(report))
            phone.feel(.done)
        } catch {
            try? FileManager.default.removeItem(at:file.deletingLastPathComponent())
            if backup.work === work { failed(error) }
        }
    }
    // What the save dialog answered. After a cancel nobody calls this, and the file goes on waiting.
    func exportMoved(_ result: Result<URL,Error>) {
        guard case .ready(let report) = backup.stage else { return }
        switch result {
        case .success:
            backup.stop()
            (backup.stage,backup.password,backup.again,backup.problem) = (.stored(report),"","",nil)
            phone.feel(.done)
        case .failure(let error):
            backup.problem = "The file was not saved. \(error.localizedDescription)"
            phone.feel(.warning)
        }
    }

    func chooseImport(_ chosen: Result<URL,Error>) async {
        guard backup.page == .importing, backup.stage == .asking else { return }
        let (work,_) = begin()
        backup.stage = .fetching
        do {
            let file = try chosen.get()
            let source = try await Task.detached(priority:.userInitiated) { try ExportSource.chosen(file) }.value
            guard backup.work === work else { return }
            (backup.source,backup.stage) = (source,.asking)
        } catch { if backup.work === work { failed(error) } }
    }
    // Looks at the whole file first. Then everything that is not here yet comes in, in one step.
    func runImport() async {
        guard let session = session, let source = backup.source, backup.page == .importing, backup.stage == .asking else { return }
        guard !Export.tidy(backup.password).isEmpty else { backup.problem = "Enter the File Password."; phone.feel(.warning); return }
        let (work,progress) = begin(), done = phone.keepRunning("Import"), password = backup.password
        defer { done() }
        backup.stage = .working
        do {
            let contents = try await Task.detached(priority:.userInitiated) { try source.open(password) { progress($0/2) } }.value
            let brought = try await session.importing(contents) { progress(0.5+$0/2) }
            let list = await session.items(), trash = await session.trash()
            guard backup.work === work else { return }
            show(list)
            bin.show(trash)
            backup.stage = .brought(brought,titles:brought.items.compactMap { id in list.first { $0.id == id }?.shownTitle }.sorted { $0.localizedStandardCompare($1) == .orderedAscending })
            (backup.password,backup.source) = ("",nil)
            phone.feel(.done)
            syncNow()
        } catch { if backup.work === work { failed(error) } }
    }
}

// What the pages say. Numbers of cards are never in these words.
extension ExportReport {
    var words: String { "\(Self.count(items,"item")) and \(Self.count(pictures,"picture")), \(ByteCountFormatter.string(fromByteCount:Int64(size),countStyle:.file))" }
    // Named before the file is handed over
    var left: String? {
        var parts: [String] = []
        if !missing.isEmpty {
            parts.append("Not in the file, because \(missing.count == 1 ? "it is" : "they are") not on this \(Device.name) or \(missing.count == 1 ? "does" : "do") not open: \(missing.joined(separator:", ")).")
        }
        if newer > 0 { parts.append("\(Self.count(newer,"entry","entries")) from a newer version of TouchSafe \(newer == 1 ? "is" : "are") not in the file either. Update the app, then export again.") }
        return parts.isEmpty ? nil : parts.joined(separator:" ")
    }
    static func count(_ n: Int,_ one: String,_ many: String? = nil) -> String { "\(n) \(n == 1 ? one : many ?? one+"s")" }
}
extension Imported {
    var title: String { items.isEmpty ? "Nothing new" : "\(ExportReport.count(items.count,"item")) came in" }
    var words: String {
        var parts: [String] = []
        if !items.isEmpty { parts.append(pictures == 0 ? "No pictures came with \(items.count == 1 ? "it" : "them")." : "With \(ExportReport.count(pictures,"picture")).") }
        if here > 0 { parts.append("\(ExportReport.count(here,"item")) \(here == 1 ? "was" : "were") here already and \(here == 1 ? "stays as it is" : "stay as they are").") }
        if items.isEmpty && here == 0 { parts.append("The file holds no items.") }
        return parts.joined(separator:" ")
    }
    var left: String? { missing.isEmpty ? nil : "The file does not hold \(missing.count == 1 ? "this picture" : "these pictures"): \(missing.joined(separator:", "))." }
    var trashed: String? { aside.isEmpty ? nil : "There was a second text for \(Question.list(aside)). It waits in the Trash for 30 days." }
}

#if DEBUG
extension ExportReport { static let demo = ExportReport(items:6,pictures:4,size:8_400_000,missing:["Back picture of Cedar Travel Rewards"]) }
extension AppModel {
    // For pictures of one page
    func showBackup(_ page: BackupDesk.Page,_ stage: BackupDesk.Stage,_ source: ExportSource? = nil) {
        backup.open(page)
        (backup.stage,backup.source) = (stage,source)
    }
}
#endif
