import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// Pictures and files on their way in. Each way hands over data in memory and never a file of ours.
enum Incoming {
    struct Trouble: LocalizedError {
        let text: String
        init(_ text: String) { self.text = text }
        var errorDescription: String? { text }
    }
    private static let most = 100_000_000
    static func checked(_ data: Data?) throws -> Data {
        guard let data = data, !data.isEmpty else { throw Trouble("The picture did not arrive. Try again.") }
        guard data.count <= most else { throw tooLarge }
        return data
    }
    private static var tooLarge: Trouble { Trouble("This picture is too large. Choose one under 100 MB.") }
    static func library(_ item: PhotosPickerItem) async throws -> Data { try checked(try await item.loadTransferable(type:Data.self)) }
    // Read where it is. It may still have to come from iCloud, so the system is asked for it first.
    static func file(_ url: URL) throws -> Data {
        guard case .picture(let data) = try any(url,picturesOnly:true) else { throw Trouble("This is not a picture.") }
        return data
    }
    // A picture is cleaned like every other one, and any other file is kept as it came. Its size is known before anything is read.
    static func any(_ url: URL,picturesOnly: Bool = false) throws -> Arriving {
        let allowed = url.startAccessingSecurityScopedResource()
        defer { if allowed { url.stopAccessingSecurityScopedResource() } }
        var problem: NSError?, found: Result<Arriving,Error> = .failure(Trouble("The file could not be opened. Try again."))
        NSFileCoordinator().coordinate(readingItemAt:url,options:.withoutChanges,error:&problem) { place in
            found = Result {
                let facts = try place.resourceValues(forKeys:[.fileSizeKey,.contentTypeKey,.isDirectoryKey])
                guard facts.isDirectory != true else { throw Trouble("A folder cannot be added. Choose a file in it.") }
                let type = facts.contentType?.identifier ?? Files.type(of:place.lastPathComponent), size = facts.fileSize ?? 0
                if picturesOnly || Files.isPicture(type) {
                    if size > most { throw tooLarge }
                    return .picture(try checked(Data(contentsOf:place)))
                }
                if size > PhotoStore.fileLimit { throw Trouble(Files.tooLarge) }
                let data = try Data(contentsOf:place)
                guard !data.isEmpty else { throw Trouble("This file is empty. Nothing was added.") }
                guard data.count <= PhotoStore.fileLimit else { throw Trouble(Files.tooLarge) }
                return .file(.file(data,name:place.lastPathComponent,type:type))
            }
        }
        if let problem = problem { throw problem }
        return try found.get()
    }
    static func pasted(_ copied: [NSItemProvider]) async throws -> Data {
        guard case .picture(let data) = try await provided(copied,picturesOnly:true) else { throw Trouble("There is no picture on the clipboard. Copy it again.") }
        return data
    }
    // From the clipboard or a drop: a picture where there is one, otherwise the first file. Text alone is not a file.
    static func provided(_ given: [NSItemProvider],picturesOnly: Bool = false) async throws -> Arriving {
        let picture = given.first { item in picturesOnly ? item.hasItemConformingToTypeIdentifier(UTType.image.identifier) : item.registeredTypeIdentifiers.contains(where:Files.isPicture) }
        if let picture { return .picture(try checked(try await load(picture,UTType.image.identifier))) }
        guard !picturesOnly else { throw Trouble("There is no picture on the clipboard. Copy it again.") }
        for item in given {
            // The most exact type that is data and not only words.
            guard let type = item.registeredTypeIdentifiers.first(where:{ id in UTType(id).map { $0.conforms(to:.data) && !$0.conforms(to:.plainText) && !$0.conforms(to:.url) } ?? false }) else { continue }
            let data = try await load(item,type)
            guard !data.isEmpty else { continue }
            guard data.count <= PhotoStore.fileLimit else { throw Trouble(Files.tooLarge) }
            return .file(.file(data,name:Files.name(item.suggestedName,type:type,or:"Added File"),type:type))
        }
        throw Trouble("There is no picture or file here. Copy it again.")
    }
    // iOS always answers this, also when the other device of a shared clipboard is gone.
    private static func load(_ item: NSItemProvider,_ type: String) async throws -> Data {
        try await withCheckedThrowingContinuation { answer in
            _ = item.loadDataRepresentation(forTypeIdentifier:type) { data,problem in
                if let data { answer.resume(returning:data) } else { answer.resume(throwing:problem ?? Trouble("It did not arrive. Try again.")) }
            }
        }
    }
}
