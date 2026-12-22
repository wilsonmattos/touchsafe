import Foundation

// What allows one step of Settings to change something after Face ID or Touch ID said yes. It is taken before the question and
// ends when the vault locks, Settings closes, or another page of it opens (AppModel.endSteps). So a yes that comes too late,
// for a page that is gone, changes nothing. A step never takes a new one after its question.
final class StepPass: @unchecked Sendable {
    private let lock = NSLock()
    private var ended = false
    var holds: Bool { lock.withLock { !ended } }
    // Waits for a write that has begun in run, so a lock comes before the whole of it or after it, never in between.
    func end() { lock.withLock { ended = true } }
    // For a write away from the main thread. Nothing in it may wait for the main thread.
    func run<T>(_ write: () throws -> T) throws -> T {
        try lock.withLock {
            guard !ended else { throw LockProblem.canceled }
            return try write()
        }
    }
}
