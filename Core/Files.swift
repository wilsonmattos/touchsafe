import Foundation
import UniformTypeIdentifiers

// Files of any kind besides the pictures, "Pictures & files" on the screens. A file is kept byte for byte as it came,
// and everything else is as for a photo (Design/PHOTOS.md): its own sealed file with its own key, the same waiting
// name, the same sending, Trash, Delete for Good, export and import. Its name and type are in the vault, sealed.
// Only the viewer and the share sheet see it decrypted, in a copy in the temporary folder that is erased as soon as
// they end, at every lock and at the start, see FileCopies.

// What a screen may know about a file. Its key is never in here.
struct FileInfo: Equatable, Hashable, Sendable {
    let name: String            // as it came, such as "Policy.pdf"
    let type: String            // its type identifier, such as "com.adobe.pdf"
    let size: Int               // bytes of the file itself
}

extension PhotoStore {
    static let fileLimit = 50_000_000               // bytes of one file as it came
    static let largest = sealedSize(ofFile:fileLimit)   // of any sealed file, a picture or a file. Only for reading
}

extension NewPhoto {
    // A file as it came. It has no side, and nothing in it is read or changed.
    static func file(_ data: Data,name: String,type: String) -> NewPhoto {
        NewPhoto(picture:CleanPicture(jpeg:data,width:0,height:0),side:.other,file:FileInfo(name:Files.name(name),type:type,size:data.count))
    }
}

extension PhotoInfo {
    var isPicture: Bool { file == nil && !newer }
}

extension Item {
    var pictures: [PhotoInfo] { photos.filter(\.isPicture) }
    var files: [PhotoInfo] { photos.filter { !$0.isPicture } }      // also those of a newer kind, which show as files
}

enum Files {
    static let tooLarge = "This file is larger than 50 MB. Choose a smaller one."
    // A name that is safe as the last part of a path, whatever another device wrote: no folders, no hidden file,
    // nothing that the system reads as a sign. The ending stays.
    static func name(_ given: String) -> String {
        let bad = CharacterSet(charactersIn:"/:\\").union(.controlCharacters).union(.newlines).union(.illegalCharacters)
        var name = String(String.UnicodeScalarView(given.unicodeScalars.map { bad.contains($0) ? "-" : $0 })).trimmingCharacters(in:.whitespaces)
        while name.hasPrefix(".") { name.removeFirst() }
        name = name.trimmingCharacters(in:.whitespaces)
        if name.utf8.count > 160 {
            let ending = (name as NSString).pathExtension, base = (name as NSString).deletingPathExtension
            let room = 150-ending.utf8.count
            var short = ""
            for character in base where short.utf8.count+String(character).utf8.count <= room { short.append(character) }
            name = ending.isEmpty || ending.utf8.count > 10 ? String(short) : short+"."+ending
        }
        return name.isEmpty ? "File" : name
    }
    // The type that the system gives a file of this name. Anything else is plain data.
    static func type(of name: String) -> String {
        UTType(filenameExtension:(name as NSString).pathExtension)?.identifier ?? UTType.data.identifier
    }
    // A name for a file that came without one, such as a pasted one: "Pasted File.pdf".
    static func name(_ given: String?,type: String,or fallback: String) -> String {
        let base = given.map(name) ?? fallback
        guard (base as NSString).pathExtension.isEmpty, let ending = UTType(type)?.preferredFilenameExtension else { return base }
        return base+"."+ending
    }
    // Whether a picture is better kept as a picture: it is drawn again without place, camera and date, as every
    // other picture. Any other file is kept as it came.
    static func isPicture(_ type: String) -> Bool {
        guard let kind = UTType(type) else { return false }
        return [UTType.jpeg,.png,.heic,.heif,.tiff,.bmp,.gif,.webP].contains { kind.conforms(to:$0) }
    }
}

extension FileInfo {
    var sizeWords: String { ByteCountFormatter.string(fromByteCount:Int64(size),countStyle:.file) }
    // What it is in a word or two, and a sign for it, by its type.
    var kind: (words: String,symbol: String) {
        guard let type = UTType(type) else { return ("File","doc") }
        if type.conforms(to:.pdf) { return ("PDF","doc.richtext") }
        if type.conforms(to:.image) { return ("Picture","photo") }
        if type.conforms(to:.movie) || type.conforms(to:.video) { return ("Video","film") }
        if type.conforms(to:.audio) { return ("Sound","waveform") }
        if type.conforms(to:.spreadsheet) { return ("Spreadsheet","tablecells") }
        if type.conforms(to:.presentation) { return ("Presentation","rectangle.on.rectangle") }
        if type.conforms(to:.archive) { return ("Archive","doc.zipper") }
        if type.conforms(to:.text) || type.conforms(to:.compositeContent) { return ("Document","doc.text") }
        return ("File","doc")
    }
}

// A file, decrypted for the viewer or the share sheet. The only place where TouchSafe writes one in the clear.
struct OpenedFile: Identifiable, Equatable, Sendable {
    let id: UUID                    // of the file in the vault
    let item: UUID
    let name: String
    let url: URL                    // inside its own folder in the temporary folder
    var folder: URL { url.deletingLastPathComponent() }
}

enum FileCopies {
    static let prefix = "TouchSafe-Open-"     // its own name: in tests the temporary folder is shared with other programs
    #if os(iOS)
    private static let writing: Data.WritingOptions = [.completeFileProtection,.withoutOverwriting]      // unreadable while the device is locked
    #else
    private static let writing: Data.WritingOptions = [.withoutOverwriting]
    #endif
    // In a folder of its own, under its own name, for the owner alone.
    static func write(_ data: Data,of photo: PhotoInfo,in item: UUID,scratch: URL) throws -> OpenedFile {
        let folder = scratch.appendingPathComponent(prefix+UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let name = Files.name(photo.file?.name ?? "File"), url = folder.appendingPathComponent(name)
        do {
            try data.write(to:url,options:writing)
            try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
        } catch { try? FileManager.default.removeItem(at:folder); throw error }
        return OpenedFile(id:photo.id,item:item,name:name,url:url)
    }
    static func erase(_ file: OpenedFile?) { if let file { try? FileManager.default.removeItem(at:file.folder) } }
}

extension [NewPhoto] {
    // Sealed for a save, each with the limit of what it is, and what each holds by the ID of its sealed file.
    func sealed() throws -> (adding: [VaultBody.Adding],holding: [UUID:PhotoFile.Holds]) {
        var adding: [VaultBody.Adding] = [], holding: [UUID:PhotoFile.Holds] = [:]
        for new in self {
            let photo = try new.file == nil ? PhotoStore.seal(new.picture.jpeg) : PhotoStore.sealFile(new.picture.jpeg)
            adding.append((photo:photo,picture:new.picture,side:new.side))
            if let file = new.file { holding[photo.id] = .file(name:Files.name(file.name),type:file.type) }
        }
        return (adding,holding)
    }
}

// Something on its way into a form, in memory: a picture, which is cleaned and cut as every picture, or a file,
// which is kept as it came.
enum Arriving: Sendable {
    case picture(Data), file(NewPhoto)
}

extension AppModel {
    func arrive(_ arriving: Arriving,into form: CardForm) async {
        switch arriving {
        case .picture(let data): await cut(data,into:form)
        case .file(let file): add(file,to:form)
        }
    }
    // Into the form as it is. It is sealed with Save, like every new picture.
    func add(_ file: NewPhoto,to form: CardForm) {
        guard file.file != nil, !form.saving else { return }
        form.problem = nil
        form.shots.append(CardForm.Shot(side:.other,source:.file(file)))
    }
}
