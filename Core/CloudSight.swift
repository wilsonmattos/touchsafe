import Foundation

// How this device sees the app's own folder in iCloud. Tests put a folder of their own here and pretend to be a slow iCloud.
struct CloudSight: Sendable {
    // `unknown`: the file is here and iCloud says nothing of it. Read as here by every caller, except the note of a Recovery Key,
    // which is never sure of itself on it, see CloudBox.note(after:).
    enum Copy: Sendable { case missing, older, newest, unknown }
    var account: @Sendable () -> Data?              // which Apple Account. nil: nobody is signed in, or iCloud Drive is off
    var folder: @Sendable () -> URL?                // may take a moment the first time
    // Keeps reporting every name iCloud knows of, from the top of the folder, and whether its first list is complete.
    // The result stops it.
    var watch: @Sendable (DispatchQueue,@escaping @Sendable (Set<String>,Bool) -> Void) -> @Sendable () -> Void
    var copy: @Sendable (URL) -> Copy = CloudSight.here
    var fetch: @Sendable (URL) -> Void = { try? FileManager.default.startDownloadingUbiquitousItem(at:$0) }
    // Why a file does not leave this device. nil: it left, or is leaving.
    var stuck: @Sendable (URL) -> String? = CloudSight.leaving
    // Whether it has reached iCloud. nil: iCloud does not say.
    var left: @Sendable (URL) -> Bool? = CloudSight.arrived
    var writes: @Sendable (URL) -> Bool = { _ in true }    // false: tests end the app before this write
    // In one step that fails when the place is taken, so never over a file that came there meanwhile.
    var move: @Sendable (URL,URL) throws -> Void = { if renamex_np($0.path,$1.path,UInt32(RENAME_EXCL)) != 0 { throw POSIXError(POSIXErrorCode(rawValue:errno) ?? .EIO) } }

    static let here: @Sendable (URL) -> Copy = { url in
        guard FileManager.default.fileExists(atPath:url.path) else { return .missing }
        var fresh = url
        fresh.removeAllCachedResourceValues()
        switch try? fresh.resourceValues(forKeys:[.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus {
        case .some(.notDownloaded): return .missing
        case .some(.downloaded): return .older
        case .some(.current): return .newest
        default: return .unknown
        }
    }
    static let leaving: @Sendable (URL) -> String? = { url in
        var fresh = url
        fresh.removeAllCachedResourceValues()
        guard let error = try? fresh.resourceValues(forKeys:[.ubiquitousItemUploadingErrorKey]).ubiquitousItemUploadingError else { return nil }
        return error.code == NSUbiquitousFileNotUploadedDueToQuotaError ? CloudWords.full : error.localizedDescription
    }
    static let arrived: @Sendable (URL) -> Bool? = { url in
        var fresh = url
        fresh.removeAllCachedResourceValues()
        return try? fresh.resourceValues(forKeys:[.ubiquitousItemIsUploadedKey]).ubiquitousItemIsUploaded
    }
    #if !TESTING
    static let live = CloudSight(account:{
        guard let token = FileManager.default.ubiquityIdentityToken else { return nil }
        return (token as? Data) ?? (try? NSKeyedArchiver.archivedData(withRootObject:token,requiringSecureCoding:false))
    },folder:{
        FileManager.default.url(forUbiquityContainerIdentifier:"iCloud.com.rapidcrush.touchsafe")?.appendingPathComponent("Documents",isDirectory:true)
    },watch:{ queue,report in
        let query = CloudQuery(queue,report)
        return { query.stop() }
    })
    #endif
}

enum CloudWords {
    static var off: String { Device.now == .mac ? "iCloud Drive is off. Turn it on in System Settings, under your name, iCloud." : "iCloud Drive is off. Turn it on in Settings, under your name, iCloud, iCloud Drive." }
    // On the Recovery Key page until Saved. Apple Passwords opens with the device passcode, so the key would be as safe as that.
    static var keyNotSaved: String {
        "Not saved yet. Save it now in a password manager that has its own password, not in Apple Passwords on this \(Device.name). Anyone who knows your \(Device.name) \(Device.passcode) can open that. Without the Recovery Key nobody can open your items when all your devices are lost, not even you."
    }
    static let late = "The Recovery Key has not arrived from iCloud Keychain yet."
    static let wrong = "That Recovery Key does not open your TouchSafe files. Nothing was changed."
    // A key that a Start Over or Change Recovery Key replaced, typed. See CloudBox.replaced.
    static let replaced = "This Recovery Key was replaced by a newer one. Type the newer one. Nothing was changed."
    // The same, when it is only probable, see CloudBox.Replaced, on a device that is connected.
    static let maybeReplaced = "A newer Recovery Key may have replaced this one. Type the newer one. Nothing was changed."
    // No device file at the top opens with it, and iCloud Keychain does not have it, so nothing can check it yet.
    static var notProven: String { "No TouchSafe file in iCloud opens with that Recovery Key yet. If it is your newest one, check that this \(Device.name) is online and wait for the file of your other device. Nothing was changed." }
    static let downloading = "iCloud is still downloading your TouchSafe files. Try again in a minute."
    static var slow: String { "iCloud has not answered yet. Check that this \(Device.name) is online, then try again." }
    static func notBrought(_ n: Int) -> String { "iCloud has not brought \(n) of the files of your devices yet. Check that this \(Device.name) is online and try again in a minute. Nothing was changed." }
    static let nothing = "There is nothing in iCloud to connect to yet."
    // On the page that asks for the key. True also when no other device has one, or when nothing shows which one is the newest.
    static let needsKey = "TouchSafe needs your newest Recovery Key, and it has not arrived from iCloud Keychain. Wait a moment, or type it. "+shownThere
    static let unproven = "TouchSafe in iCloud was started over, or its Recovery Key was changed, and no file in iCloud shows which Recovery Key is the newest. Wait a moment, or type your newest one. "+shownThere+" If nobody has it anymore, you can begin a new iCloud copy."
    static var missing: String { "iCloud named files and has not brought them, so TouchSafe cannot tell which Recovery Key is the newest. Check that this \(Device.name) is online, or type your newest Recovery Key. "+shownThere }
    private static let shownThere = "A device that is connected shows it in Settings, under Recovery Key."
    static var full: String { "Your iCloud storage is full. Your newest changes are only on this \(Device.name)." }
    // Two devices that each made a Recovery Key. The older one stays, see CloudFile.isOlder.
    static let older = "Another device uses a different Recovery Key. Connect, and your items come together. Nothing is lost."
    static let split = "Another device made a Recovery Key of its own. Open TouchSafe there and connect. Then your items come together. "+notUsed
    static let notUsed = "If you no longer use that device, remove it in Settings, under Devices."
    static let stranger = "A file of another device does not open with your Recovery Key, or it is damaged. Nothing is erased until that is solved."
    static let newer = "Another device uses a newer version of TouchSafe. Update the app on this \(Device.name)."
    static let waits = "iCloud is still downloading this device's own file. Your changes are saved here and are sent after that."
    static var waitsLong: String { waits+lasts }
    static var gathering: String { "iCloud is still bringing the files of your other devices. Your changes are saved here and are sent after that."+lasts }
    // While a file of a Start Over that this device needs is not here yet
    static var asideWaits: String { "iCloud is still downloading files that were set aside when TouchSafe was started over. Your changes are saved here and are sent after that."+lasts }
    // Its own file is in a Not Put Back folder, and it cannot tell whether it was removed, see CloudRound.ownLeft
    static var leftUnsure: String { "A Start Over that did not finish moved this device's file in iCloud, and the files of your other devices cannot all be read. Your changes are saved here. Open TouchSafe on your other devices."+lasts }
    private static var lasts: String { " If this lasts, check that this \(Device.name) is online, or turn iCloud off here and on again." }
    // Start Over, see CloudBox.startOver
    static let notAside = "TouchSafe could not set aside what is in iCloud. Everything there is as it was, and nothing was erased. Try again."
    static let notBack = "Start Over did not finish, and a part of what was in iCloud could not go back to its place. That part is in a folder there named Not Put Back. Nothing was erased. Choose Start Over in iCloud again."
    static let halfAside = "Start Over stopped halfway. A part of what was in iCloud is in a folder there named Set Aside, and nothing was erased. Choose Start Over in iCloud again to finish. Until then your other devices keep their changes to themselves."
    static var behind: String { "TouchSafe in iCloud was started over on another device. Nothing was erased. Type the new Recovery Key to connect. "+noneHasIt+" Until then your changes stay on this \(Device.name)." }
    // Nobody can tell from here whether another device kept the new key, so every page says both ways.
    static var noneHasIt: String { "If no other device has one, turn iCloud off on this \(Device.name) and on again." }
    // Its own file is gone from iCloud, and the files there have a key that it never had, see CloudRound.visitCloud. Why is not
    // known here: another copy was begun, or this device was removed and the key was changed.
    static var foreign: String { "The files in iCloud now use a Recovery Key that this \(Device.name) never had. Your items here are kept. Type that Recovery Key to connect. "+noneHasIt+" Until then your changes stay on this \(Device.name)." }
    static let stillOld = "A device still uses a Recovery Key that was replaced. Open TouchSafe there and type the new Recovery Key. "+notUsed
    // Delete the iCloud Copy, see CloudRound.eraseCloud
    static let stillUsed = "Another device still uses iCloud. Turn iCloud off there first, or remove it in Settings, under Devices. Nothing was erased."
    static let notHereYet = "Some pictures and files of your items have not arrived on this device yet. Nothing was erased."
    static let ownAway = "iCloud has a file of this device that has not arrived here yet, and it may hold items that are nowhere else. Nothing was erased."
    static let anotherAccount = "This iCloud belongs to another Apple Account. Nothing was erased."
    static var unreachable: String { "iCloud could not be reached. Nothing in iCloud was erased yet, and iCloud is off on this \(Device.name). Try Delete the Rest when this \(Device.name) is online." }
}

#if !TESTING
// iCloud's own list of files, which also names those that are not here yet.
private final class CloudQuery: @unchecked Sendable {
    private let query = NSMetadataQuery(), line = OperationQueue()
    private var listeners: [NSObjectProtocol] = []
    private var done = false
    init(_ queue: DispatchQueue,_ report: @escaping @Sendable (Set<String>,Bool) -> Void) {
        line.underlyingQueue = queue
        line.maxConcurrentOperationCount = 1
        query.operationQueue = line
        query.searchScopes = [NSMetadataQueryUbiquitousDocumentsScope]
        query.predicate = NSPredicate(format:"%K LIKE '*'",NSMetadataItemFSNameKey)
        for name in [Notification.Name.NSMetadataQueryDidFinishGathering,.NSMetadataQueryDidUpdate,.NSMetadataQueryGatheringProgress] {
            listeners.append(NotificationCenter.default.addObserver(forName:name,object:query,queue:nil) { [weak self] note in
                guard let self = self else { return }
                if note.name == .NSMetadataQueryDidFinishGathering { self.done = true }
                report(self.names(),self.done)
            })
        }
        line.addOperation { [self] in query.start() }
    }
    private func names() -> Set<String> {
        var found: Set<String> = []
        query.enumerateResults { item,_,_ in
            guard let url = (item as? NSMetadataItem)?.value(forAttribute:NSMetadataItemURLKey) as? URL else { return }
            let parts = url.pathComponents
            guard let top = parts.lastIndex(of:"Documents"), top+1 < parts.count else { return }
            found.insert(CloudName.plain(parts[(top+1)...].joined(separator:"/")))
        }
        return found
    }
    func stop() {
        listeners.forEach(NotificationCenter.default.removeObserver)
        listeners = []
        line.addOperation { [self] in query.stop() }
    }
}
#endif
