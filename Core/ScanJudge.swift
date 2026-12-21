import CoreGraphics
import Foundation

// What one look through the camera found.
struct ScanSight: Equatable, Sendable {
    var at: TimeInterval
    var cards: [FoundCard]
    var brightness: Float = 0.7     // of the brighter parts, 0 to 1
    var strained = false            // the camera cannot make it any brighter
    var tall: CGFloat = 4.0/3
}

// Decides from one look after the other when to take the picture, and which one hint helps now.
// Made for a hand that trembles: nothing has to stand still for long, a moment between two
// movements is enough, and the longer somebody tries, the less is asked for.
struct ScanJudge: Sendable {
    struct Verdict: Equatable, Sendable { var hint: ScanHint, take: Bool, card: CardQuad?, turned: Bool }
    let step: ScanStep
    var window: ScanWindow
    // The other side, when it was taken just before: it must not be taken for this one.
    private let other: ScanPrint?
    private let mustTurn: Bool
    private(set) var turned: Bool
    private var start: TimeInterval?, lastCard: TimeInterval?, lastLook: TimeInterval?, lastFit: TimeInterval?
    private var lastShaped: TimeInterval?       // when something of the right shape was last seen
    private var fitTime: TimeInterval = 0                               // how long it has been right, without the gaps
    private var recent: [(at: TimeInterval,fits: Bool,blur: CGFloat)] = []
    private var before: (at: TimeInterval,middle: CGPoint)?
    private var keeper = HintKeeper()
    private var left = false            // the card was away since this side was asked for
    private var lost: TimeInterval?     // since when no card is seen

    static let dwell: TimeInterval = 0.6        // at least so long in the frame, so nobody is taken by surprise
    static let patience: TimeInterval = 3       // after this the most is allowed

    init(_ step: ScanStep,window: ScanWindow,after other: ScanPrint? = nil,mustTurn: Bool = false) {
        self.step = step; self.window = window; self.other = other; self.mustTurn = mustTurn || other != nil
        turned = !self.mustTurn
    }
    mutating func look(_ sight: ScanSight) -> Verdict {
        let now = sight.at
        if start == nil { start = now }
        let (raw,card) = judge(sight)
        // How fast it moves, in widths of the card in a second.
        var speed: CGFloat = 0
        if let card = card {
            if let last = before, now > last.at, now-last.at < 0.5 { speed = CardQuad.far(card.quad.middle,last.middle)/card.quad.long/CGFloat(now-last.at) }
            before = (now,card.quad.middle)
        }
        let fits = raw == .good
        if fits {
            if let last = lastFit, now-last <= 0.5 { fitTime += now-last } else { fitTime = 0 }     // a short gap does not start over
            lastFit = now
        }
        recent.append((now,fits,card?.blur ?? 1))
        recent.removeAll { now-$0.at > 1.2 }
        var take = false
        if fits, let card = card, fitTime >= Self.dwell {
            let ease = CGFloat(min(1,(fitTime-Self.dwell)/Self.patience)), near = recent.filter { now-$0.at <= 0.8 }
            let share = Double(near.filter(\.fits).count)/Double(max(1,near.count)), sharpest = near.filter(\.fits).map(\.blur).min() ?? 1
            take = near.count >= 3 && share >= 0.6 && speed <= 0.4+2*ease && card.blur <= 0.010+0.010*ease && card.blur <= sharpest*1.3+0.001
        }
        lastLook = now
        return Verdict(hint:keeper.offer(raw,at:now),take:take,card:card?.quad,turned:turned)
    }

    private mutating func judge(_ sight: ScanSight) -> (ScanHint,FoundCard?) {
        let now = sight.at, dark = sight.brightness < 0.2 || sight.strained
        let sure = sight.cards.filter(\.isCertain), middle = CGPoint(x:window.guide.midX,y:window.guide.midY)
        let fitting = sure.filter { step.shape.part(of:$0.quad) != nil }
        // A box printed on a page whose own edges are not seen is no reason for "Show only the page": that page is still not found.
        let large = max(window.guide.width,window.guide.height)*0.6, candidates = step.shape.paper ? sure.filter { $0.quad.long > large } : sure
        let nearest = (fitting.isEmpty ? candidates : fitting).min { CardQuad.far($0.quad.middle,middle) < CardQuad.far($1.quad.middle,middle) }
        guard var card = nearest else {
            if lost == nil { lost = now }
            if now-(lost ?? now) >= 0.4 {
                left = true
                // "Now turn it over" stays long enough to be read, and longer when there is no look of the last side to go by.
                if now-(start ?? now) >= (other == nil ? 3 : HintKeeper.least) { turned = true }
            }
            // Little light is to blame sooner when nothing can be found in it.
            if dark || sight.brightness < 0.32 { return (.light,nil) }
            // Something of the right size that goes over the edge of the picture.
            let parts = sight.cards.filter { $0.cut && $0.seen >= 2 && $0.quad.long > window.guide.width*0.5 }
            // Two clear sides say how large it is. Larger than the picture, it has to go farther away.
            if sight.cards.contains(where:{ $0.apart*step.shape.ratio > window.visible.width*0.97 }) { return (.farther,nil) }
            if !parts.isEmpty { return (parts.contains(where:\.fills) ? .farther : .whole,nil) }
            return (now-(lastCard ?? start ?? now) > 6 ? .search : .aim,nil)
        }
        lost = nil; lastCard = now
        // Only something of another shape, for long: perhaps the panel on the back of a card whose own edge does not show on
        // this table. Then the frame lets go of it, and the hint says that the card is not found and that Take Picture works.
        guard let part = step.shape.part(of:card.quad) else { return now-(lastShaped ?? start ?? now) > 6 ? (.search,nil) : (.shape,card) }
        lastShaped = now
        card.quad = part
        // Before everything else: the side that was just taken is still there.
        if mustTurn {
            if isSame(card) { return (.turn,card) }
            turned = true
        }
        let wanted = max(window.guide.width,window.guide.height), standing = part.height > part.width
        let room = standing ? min(wanted,window.visible.height*0.9) : wanted
        if !part.inside(window.visible.insetBy(dx:0.004,dy:0.004)) { return (part.long > room*1.05 ? .farther : .whole,card) }
        if part.long < room*(standing ? 0.5 : 0.62) { return (.closer,card) }
        if part.lean > 0.17 { return (.flat,card) }
        let others = fitting.filter { $0.quad != nearest?.quad && $0.quad.area > part.area*0.4 && CardQuad.far($0.quad.middle,part.middle) > part.long*0.4 && $0.quad.inside(window.visible) }
        if !others.isEmpty { return (.one,card) }
        if dark { return (.light,card) }
        if card.glare > 0.012 { return (.glare,card) }
        return (.good,card)
    }
    private func isSame(_ card: FoundCard) -> Bool {
        // Pages of one letter look much alike in small. One that was taken away and laid down again is the next one.
        if step.pages, left { return false }
        guard let other = other, let now = card.print, other.contrast >= 8, now.contrast >= 8 else {
            // Nothing to compare, such as on a blank card. Then it must have been away for a moment.
            if let other = other, let now = card.print, abs(other.contrast-now.contrast) > 8 { return false }
            return !left
        }
        return now.likeness(other) > 0.72
    }
}

// Holds on to a hint long enough to be read. Another one takes over only when most looks of the
// last moment ask for it, so two that take turns never flicker.
struct HintKeeper: Sendable {
    static let least: TimeInterval = 1.6, moment: TimeInterval = 0.8
    private(set) var shown = ScanHint.aim
    private var since: TimeInterval?, asked: [(at: TimeInterval,hint: ScanHint)] = []
    mutating func offer(_ hint: ScanHint,at now: TimeInterval) -> ScanHint {
        if since == nil { since = now }
        asked.append((now,hint))
        asked.removeAll { now-$0.at > Self.moment }
        guard hint != shown, now-(since ?? now) >= Self.least, let first = asked.first, now-first.at >= Self.moment*0.7 else { return shown }
        if Double(asked.filter { $0.hint == hint }.count) >= Double(asked.count)*0.65 { shown = hint; since = now }
        return shown
    }
}

// Turns the frame on the screen to the way the document lies. Only a document that is certain and of the
// right shape counts, and only when most looks of the last moment agree, so a hand that wavers does not make
// the frame jump. After a turn by hand it waits a little: the person may know better while nothing is seen.
struct FrameFollower: Sendable {
    static let moment: TimeInterval = 0.8, least = 3, share = 0.75, hold: TimeInterval = 3
    private var recent: [(at: TimeInterval,stands: Bool?)] = []
    private var waitsUntil = -TimeInterval.infinity, holds = false
    // The looks have a clock of their own, so the wait starts with the next one.
    mutating func turnedByHand() { holds = true; recent = [] }
    mutating func turnedItself() { recent = [] }
    // True: the frame should turn now. `quad` is what was found and fits the shape, nil when nothing was.
    mutating func look(_ quad: CardQuad?,frameStands: Bool,at now: TimeInterval) -> Bool {
        // Nearly square says nothing about which way it lies.
        let stands: Bool? = quad.flatMap { q in q.height > q.width*1.1 ? true : q.width > q.height*1.1 ? false : nil }
        if holds { holds = false; waitsUntil = now+Self.hold }
        recent.append((now,stands))
        recent.removeAll { now-$0.at > Self.moment || $0.at > now }       // a camera that starts again may start its clock again
        guard now >= waitsUntil, recent.count >= Self.least else { return false }
        let other = recent.filter { $0.stands == !frameStands }.count
        return Double(other) >= Double(recent.count)*Self.share
    }
}
