import Foundation
import UniformTypeIdentifiers

// One picture on its way to another app. It is handed over from memory, as a JPEG without place,
// camera or date, and TouchSafe writes no file for it. See Design/PHOTOS.md.
final class Packet: Equatable, Sendable {
    let name: String, jpeg: Data
    // Once more without its extra parts, whoever saved it. nil: this is not a JPEG.
    init?(_ data: Data,name: String) {
        guard let bare = ImagePictureCleaner.stripped(data) else { return nil }
        self.name = name; jpeg = bare
    }
    static func == (a: Packet,b: Packet) -> Bool { a === b }
    // It offers data and no file. An app that insists on a file gets one that the system makes
    // for that app, in a place of the system's choosing.
    var provider: NSItemProvider {
        let item = NSItemProvider()
        item.suggestedName = name
        item.registerDataRepresentation(forTypeIdentifier:UTType.jpeg.identifier,visibility:.all) { [jpeg] answer in answer(jpeg,nil); return nil }
        return item
    }
}

// What Share is waiting for: which picture or file, a word the first time, or the system's share sheet.
enum Sharing: Equatable {
    case which(UUID)
    case tell(item: UUID,photo: UUID)
    case sheet(Packet)
    case file(OpenedFile)           // one file under its own name, decrypted in the temporary folder until sharing ends
}

// Light or dark. Without a choice it follows the device.
enum Look: String, CaseIterable, Sendable {
    case system, light, dark
    var title: String {
        switch self { case .system: return "Match System"; case .light: return "Light"; case .dark: return "Dark" }
    }
    var symbol: String {
        switch self { case .system: return "circle.lefthalf.filled"; case .light: return "sun.max"; case .dark: return "moon" }
    }
}

// The two things that are remembered outside the vault. Neither says anything about an item.
enum Remembered {
    static var look: Look {
        get { UserDefaults.standard.string(forKey:"look").flatMap(Look.init) ?? .system }
        set { UserDefaults.standard.set(newValue.rawValue,forKey:"look") }
    }
    // This device was removed on another one and erased itself. The door says so until a new vault is made.
    static var removedHere: Bool {
        get { UserDefaults.standard.bool(forKey:"removedHere") }
        set { UserDefaults.standard.set(newValue,forKey:"removedHere") }
    }
    // That a shared picture is out of our hands has been said.
    static var toldSharing: Bool {
        get { UserDefaults.standard.bool(forKey:"toldSharing") }
        set { UserDefaults.standard.set(newValue,forKey:"toldSharing") }
    }
}

// For some share targets iOS writes the picture into the temporary folder of this app and leaves it
// there. TouchSafe keeps nothing of its own in that folder, so all of it goes.
enum Leftovers {
    // What TouchSafe itself put into its folder for a moment, by name. The rest of the folder may be in use, such as an
    // export on its way, and in tests the folder is shared with other programs.
    static func eraseCopies(in scratch: URL) {
        for name in (try? FileManager.default.contentsOfDirectory(atPath:scratch.path)) ?? [] where name.hasPrefix(FileCopies.prefix) || name.hasPrefix(ShareRules.folderPrefix) {
            try? FileManager.default.removeItem(at:scratch.appendingPathComponent(name))
        }
    }
    static func erase(in folder: URL) {
        for name in (try? FileManager.default.contentsOfDirectory(atPath:folder.path)) ?? [] {
            try? FileManager.default.removeItem(at:folder.appendingPathComponent(name))
        }
    }
    // Where iOS puts a copy of a file that is opened in TouchSafe from AirDrop, Mail or Files: a card or a share, still
    // sealed. It goes as soon as it was read, and at every start and lock with the rest. A Mac hands over the person's
    // own file where it lies, and that one is theirs.
    static var inbox: URL? {
        #if os(iOS)
        FileManager.default.urls(for:.documentDirectory,in:.userDomainMask).first?.appendingPathComponent("Inbox",isDirectory:true)
        #else
        nil
        #endif
    }
    // At a start the system may be about to hand over a file that came with this very start, so one younger than a
    // minute stays for that. It is erased as soon as it was read.
    static func eraseInbox(now: Date = Date()) {
        guard let inbox else { return }
        let files = FileManager.default
        for name in (try? files.contentsOfDirectory(atPath:inbox.path)) ?? [] {
            let file = inbox.appendingPathComponent(name)
            let made = (try? file.resourceValues(forKeys:[.creationDateKey,.contentModificationDateKey])).flatMap { $0.creationDate ?? $0.contentModificationDate } ?? .distantPast
            if now.timeIntervalSince(made) > 60 || made > now.addingTimeInterval(60) { try? files.removeItem(at:file) }
        }
    }
    static func eraseInbox(_ file: URL) {
        guard let inbox = inbox?.standardizedFileURL.resolvingSymlinksInPath().path else { return }
        if file.standardizedFileURL.resolvingSymlinksInPath().path.hasPrefix(inbox+"/") { try? FileManager.default.removeItem(at:file) }
    }
}

extension AppModel {
    // How the app lets a share panel go that has reported the end (App/FileSheet.swift). AirDrop reports when the person
    // closes it, so it is usually on its way out already: it is waited for, never cut short. One that is still up slides
    // down. Never without the slide.
    enum PanelLeave: Equatable { case already, waitForIt, slideDown }
    static func panelLeave(up: Bool,leaving: Bool) -> PanelLeave { leaving ? .waitForIt : up ? .slideDown : .already }
}
