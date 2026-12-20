import AppKit
import UniformTypeIdentifiers

// macOS does not empty the clipboard by itself. A second, very small run of this app does it, so that a
// copied number also goes when TouchSafe was closed meanwhile. It leaves alone what another app has copied since.
enum Clipboard {
    static let seconds = 30
    static let word = "--clear-clipboard"
    static let marks = ["org.nspasteboard.ConcealedType","org.nspasteboard.TransientType"].map { NSPasteboard.PasteboardType($0) }
    // The two marks ask clipboard managers not to record it. Returns what the board counts after this copy.
    static func put(_ text: String,_ reach: Reach,on board: NSPasteboard) -> Int? {
        let item = NSPasteboardItem()
        item.setString(text,forType:.string)
        return put(item,reach,on:board)
    }
    // A picture goes the same way, as the JPEG it is.
    static func put(picture jpeg: Data,_ reach: Reach,on board: NSPasteboard) -> Int? {
        let item = NSPasteboardItem()
        item.setData(jpeg,forType:NSPasteboard.PasteboardType(UTType.jpeg.identifier))
        return put(item,reach,on:board)
    }
    private static func put(_ item: NSPasteboardItem,_ reach: Reach,on board: NSPasteboard) -> Int? {
        board.prepareForNewContents(with:reach == .thisDevice ? .currentHostOnly : [])
        for mark in marks { item.setData(Data([1]),forType:mark) }
        return board.writeObjects([item]) ? board.changeCount : nil
    }
    static func clear(_ board: NSPasteboard,ifStill count: Int) { if board.changeCount == count { board.clearContents() } }

    @MainActor static func copy(_ text: String,_ reach: Reach) { later(put(text,reach,on:.general)) }
    @MainActor static func copy(picture jpeg: Data,_ reach: Reach) { later(put(picture:jpeg,reach,on:.general)) }
    @MainActor private static func later(_ count: Int?) {
        let board = NSPasteboard.general
        guard let count = count else { return }
        let process = Process()
        process.executableURL = Bundle.main.executableURL
        process.arguments = [word,String(count),String(seconds)]
        // Without it this app has to remember it, as long as it runs.
        do { try process.run() } catch { DispatchQueue.main.asyncAfter(deadline:.now()+Double(seconds)) { clear(board,ifStill:count) } }
    }
    // The second run: waits, clears and ends. False when this is the app itself.
    static func cleans(_ words: [String]) -> Bool {
        guard words.count == 4, words[1] == word, let count = Int(words[2]), let seconds = Int(words[3]) else { return false }
        Thread.sleep(forTimeInterval:Double(min(max(0,seconds),300)))
        clear(.general,ifStill:count)
        return true
    }
}
