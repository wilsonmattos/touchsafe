import Foundation

// Something to tell the person, in words that can be shown as they are.
struct Problem: LocalizedError, Equatable {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

// Reading, writing and drawing can take a second. On the main thread that would
// freeze the screen, so it is refused there instead of being slow.
func offMain() throws {
    if Thread.isMainThread { throw Problem("The vault was used from the wrong place. Nothing was changed.") }
}
