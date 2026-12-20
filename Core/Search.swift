import Foundation

// What the search box holds: finished words, called pills, and the text still being typed. The same on the
// iPhone, the iPad and the Mac. A comma, or Return, turns the typed text into a pill. An item is listed when
// it fits ANY of the pills or the text still being typed. Inside one pill every word has to fit.
struct Search: Equatable, Sendable {
    // A comma ends a group, also in pasted text. What follows the last comma stays text.
    var text = "" { didSet { if text.contains(",") { takePills() } } }
    private(set) var pills: [String] = []

    // Nothing typed and no pill: the list is whole, and the Trash and the cloud note show.
    var isEmpty: Bool { text.isEmpty && pills.isEmpty }
    // The text counts as one more group when it is more than blanks.
    var groups: [String] { pills + (text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? [] : [text]) }

    private mutating func addPill(_ word: String) {
        let group = word.split(whereSeparator:{ $0.isWhitespace }).joined(separator:" ")
        if !group.isEmpty && !pills.contains(where:{ Self.folded($0) == Self.folded(group) }) { pills.append(group) }
    }
    private mutating func takePills() {
        var parts = text.split(separator:",",omittingEmptySubsequences:false).map(String.init)
        let open = parts.removeLast()
        for part in parts { addPill(part) }
        text = open
    }
    // Return with text in the box: the text becomes a pill. false when there is no text, so Return may do its other work.
    mutating func endText() -> Bool {
        guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return false }
        addPill(text); text = ""
        return true
    }
    mutating func removePill(at i: Int) { if pills.indices.contains(i) { pills.remove(at:i) } }
    mutating func removeLastPill() { if !pills.isEmpty { pills.removeLast() } }
    // One touch takes off everything.
    mutating func clear() { text = ""; pills = [] }

    // The items that fit any group, the ones that fit more groups first, the rest in the order they came.
    // With one group or none this is the list the search always gave.
    func find(_ items: [Item]) -> [Item] {
        let groups = self.groups
        if groups.isEmpty { return items }
        let counted = items.enumerated().compactMap { place,item -> (place: Int,count: Int,item: Item)? in
            let count = groups.filter { item.matches(group:$0) }.count
            return count == 0 ? nil : (place,count,item)
        }
        return counted.sorted { $0.count != $1.count ? $0.count > $1.count : $0.place < $1.place }.map(\.item)
    }
    func finds(_ item: Item) -> Bool { groups.isEmpty || groups.contains { item.matches(group:$0) } }

    private static func folded(_ word: String) -> String { word.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:nil) }
}

extension Item {
    // One group of a search: all of it as it is, or every one of its words. A word fits as a whole query does.
    func matches(group: String) -> Bool {
        if matches(group) { return true }
        let words = group.split(whereSeparator:{ $0.isWhitespace }).map(String.init)
        return words.count > 1 && words.allSatisfy { matches($0) }
    }
}
