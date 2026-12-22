import AppKit

// The one file here that knows the real vault, the clipboard and the settings of the Mac.
extension Services {
    @MainActor static var current: Services { Services(vault:DeviceVaultService(cloud:.live,share:ShareDevice.live),pictures:ImagePictureCleaner(),cloud:CloudBox.live,share:ShareDevice.live) }
}
// What was begun and has to be done before the app may end, such as sending to iCloud.
@MainActor enum Unfinished { static var count = 0 }
extension PhoneActions {
    @MainActor static var live: PhoneActions {
        var actions = PhoneActions()
        actions.copy = { Clipboard.copy($0,$1) }
        actions.copyPicture = { Clipboard.copy(picture:$0,.nearbyDevices) }
        // So that macOS does not end the app in the middle of a save.
        actions.keepRunning = { name in
            let work = ProcessInfo.processInfo.beginActivity(options:[.userInitiated,.suddenTerminationDisabled,.automaticTerminationDisabled],reason:name)
            Unfinished.count += 1
            return { Unfinished.count -= 1; ProcessInfo.processInfo.endActivity(work) }
        }
        actions.openSettings = { if let place = URL(string:"x-apple.systempreferences:com.apple.Touch-ID-Settings.extension") { NSWorkspace.shared.open(place) } }
        // What lies here for a moment: an export, a share or a card, all encrypted or public, until each has its place, and a file
        // of an item that was opened or shared, decrypted, for this person alone, until the viewer or the sharing ends,
        // or else at the next lock, unlock or start (AppModel.eraseCopies). The temporary folder around it belongs to
        // all apps of this person, so nothing but this one folder is ever erased.
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("com.rapidcrush.touchsafe",isDirectory:true)
        actions.scratch = { scratch }
        actions.eraseLeftovers = { Leftovers.erase(in:scratch) }
        return actions
    }
}
