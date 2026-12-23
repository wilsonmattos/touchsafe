import AppKit

// Where the window opens (Placement.swift has the geometry): centered, right under the menu bar, on the screen the person is
// using. For a click that is the screen with the mouse, for a key the one they are typing on. Every time it opens, wherever it
// was before: the place is not remembered, only the size the person gave it.
@MainActor enum WindowPlace {
    // Vars only for the tests, which bring their own displays, mouse and keys.
    static var screens: () -> [ScreenArea] = { NSScreen.screens.map { ScreenArea(frame:$0.frame,visible:$0.visibleFrame) } }
    static var mouse: () -> NSPoint = { NSEvent.mouseLocation }
    static var pressed: () -> Bool = { NSEvent.pressedMouseButtons & 1 != 0 }
    static var typing: () -> NSPoint? = { NSScreen.main.map { NSPoint(x:$0.frame.midX,y:$0.frame.midY) } }
    // Seconds since the last key and the last click anywhere on this Mac. Command-Tab ends with letting go of Command.
    static var sinceKey: () -> Double = { min(since(.keyDown),since(.flagsChanged)) }
    static var sinceClick: () -> Double = { min(since(.leftMouseDown),since(.leftMouseUp)) }
    private static func since(_ kind: CGEventType) -> Double { CGEventSource.secondsSinceLastEventType(.combinedSessionState,eventType:kind) }

    private static var asked: NSPoint?      // on the screen where the person asked for the window

    // Called before TouchSafe comes to the front, while the screen in use is still the person's own.
    static func ask(typed: Bool) { asked = typed ? typing() : mouse() }
    // A command of a menu: its key, or a click on it.
    static func ask(_ event: NSEvent?) { ask(typed:event?.type == .keyDown) }
    // The Dock, or Command-Tab and the like: the app gets no event of either, so the latest of all tells.
    static func askLatest() { ask(typed:sinceKey() < sinceClick()) }
    // On the screen of a window that is open.
    static func ask(from window: NSWindow) { asked = NSPoint(x:window.frame.midX,y:window.frame.maxY) }

    static func open(_ window: NSWindow,_ size: NSSize,least: NSSize? = nil) {
        guard let point = asked ?? typing(), let area = Placement.area(at:point,of:screens()) else {
            window.setContentSize(size)     // no display at all
            return
        }
        put(window,Placement.frame(size,in:area.visible),least)
    }
    // The displays changed while the window is open. `home` is where it was before one of them made it smaller: it goes back there
    // as soon as there is room.
    static func keep(_ window: NSWindow,_ size: NSSize,home: NSRect? = nil,least: NSSize? = nil) {
        let small = window.frame.width < size.width || window.frame.height < size.height
        if small, let home, Placement.covers(screens(),home) { put(window,home,least) } else { put(window,Placement.kept(window.frame,full:size,in:screens()),least) }
    }
    private static func put(_ window: NSWindow,_ frame: NSRect,_ least: NSSize?) {
        // Smaller than its least size only on a screen that is too small for it.
        if let least { window.contentMinSize = NSSize(width:min(least.width,frame.width),height:min(least.height,frame.height)) }
        if window.frame != frame { window.setFrame(frame,display:false) }
    }

    private static let name = "windowSize", old = "NSWindow Frame TouchSafe"
    // Up to 1.6.2 macOS kept the place and the size together: "x y width height …". The size stays, the place is dropped.
    static var size: NSSize? {
        get {
            if let kept = UserDefaults.standard.object(forKey:name) as? [Double], kept.count == 2 { return possible(kept[0],kept[1]) }
            let words = (UserDefaults.standard.string(forKey:old) ?? "").split(separator:" ").compactMap { Double($0) }
            return words.count >= 4 ? possible(words[2],words[3]) : nil
        }
        set {
            UserDefaults.standard.set(newValue.map { [Double($0.width),Double($0.height)] },forKey:name)
            UserDefaults.standard.removeObject(forKey:old)
        }
    }
    private static func possible(_ width: Double,_ height: Double) -> NSSize? {
        width.isFinite && height.isFinite && width > 0 && height > 0 ? NSSize(width:max(width,SafeWindow.least.width),height:max(height,SafeWindow.least.height)) : nil
    }
}
