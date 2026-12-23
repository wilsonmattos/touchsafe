import Foundation

// One copy into a place the person chose, away from the main thread: a slow drive or a server never stops the window, and a
// lock waits for nothing. Ended before the bytes were read, as by a lock, it writes nothing. Once it writes, it goes on to its
// end, also over a lock: the person asked for the file in this place, and stopping would leave them without it. It appears
// there whole or not at all, and the bytes go out of memory with the end of it. The same for a sealed share and for an item's
// own picture or file, which is not locked, as its panel says (decided on 2026-12-22).
@MainActor final class SafeCopy {
    private static var all: [ObjectIdentifier:SafeCopy] = [:]
    // At a lock: what has not begun to write does not begin.
    static func lock() { for copy in all.values { copy.end() } }
    private let gate = Gate()
    // `hasRead`: the source is not needed anymore. `done`: how it ended, and whether it had begun to write.
    @discardableResult static func start(_ read: @escaping @Sendable () throws -> Data,to target: URL,hasRead: @escaping @MainActor () -> Void = {},
                                         done: @escaping @MainActor (_ end: SendEnd,_ wrote: Bool) -> Void) -> SafeCopy {
        let copy = SafeCopy(), gate = copy.gate, disk = disk
        all[ObjectIdentifier(copy)] = copy
        Remembered.copyRuns = true          // the next start says so when the app ends before it does, see AppModel.start
        DispatchQueue.global(qos:.userInitiated).async {
            let end = write(read,to:target,disk) { Task { @MainActor in hasRead() }; return gate.mayWrite() }
            Task { @MainActor in
                all[ObjectIdentifier(copy)] = nil
                if all.isEmpty { Remembered.copyRuns = false }
                done(end,gate.wrote)
            }
        }
        return copy
    }
    func end() { gate.end() }

    // Between the two threads: whether it had ended when it came to the writing.
    private final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var shut = false, writes = false
        func end() { lock.withLock { shut = true } }
        func mayWrite() -> Bool { lock.withLock { writes = !shut; return writes } }
        var wrote: Bool { lock.withLock { writes } }
    }
    // How the bytes are read and written. Tests replace them, to be as slow as a server.
    struct Disk: Sendable {
        var read: @Sendable (URL) throws -> Data = { try Data(contentsOf:$0) }
        var write: @Sendable (Data,URL) throws -> Void = { try SafeCopy.place($0,$1) }
    }
    nonisolated(unsafe) static var disk = Disk()
    // Whole or not at all: beside its place first, in a folder of macOS on the same drive, then there in one step. The folder is
    // remembered until then, so the next start erases it when the app ends in the middle (Remembered.eraseCopyFolders).
    nonisolated static func place(_ data: Data,_ target: URL) throws {
        let files = FileManager.default
        Remembered.waitForErased(beside:target)
        let aside = try files.url(for:.itemReplacementDirectory,in:.userDomainMask,appropriateFor:target,create:true).appendingPathComponent(Remembered.newCopyName(),isDirectory:true)
        Remembered.copyFolder(aside,isThere:true)
        defer { Remembered.eraseCopyFolder(aside) }
        try files.createDirectory(at:aside,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        let new = aside.appendingPathComponent(target.lastPathComponent)
        try data.write(to:new)
        if files.fileExists(atPath:target.path) { _ = try files.replaceItemAt(target,withItemAt:new) } else { try files.moveItem(at:new,to:target) }
    }
    // Byte for byte, then read back. In one step, so a file being replaced (the panel asked) stays whole if this fails.
    nonisolated private static func write(_ read: () throws -> Data,to target: URL,_ disk: Disk,mayWrite: () -> Bool) -> SendEnd {
        do {
            let data = try read()
            guard mayWrite() else { return .closed }
            try disk.write(data,target)
            guard try disk.read(target) == data else { return .failed("The file was not saved correctly. Save it again.") }
            return .saved
        } catch { return .failed("The file was not saved. \(error.localizedDescription)") }
    }
}

extension Desk {
    // An item's own picture or file, from its save panel.
    func copy(_ read: @escaping @Sendable () throws -> Data,to place: URL,hasRead: @escaping @MainActor () -> Void = {}) {
        let asked = SystemPanel(model), ended = model.copyBegins()
        SafeCopy.start(read,to:place,hasRead:{ [model] in asked.answer(model,hasRead) }) { [model] end,_ in
            ended()
            asked.answer(model) {
                hasRead()
                if end == .saved { model.say("Saved as a file") }
                if case .failed(let why) = end { model.notice = Notice(title:"The file was not saved",text:why) }
            }
        }
    }
}
