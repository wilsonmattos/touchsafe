import AppKit

// Where a window of the app opens: in the middle from left to right, its top edge right under the menu bar, on the screen in
// use, and whole. Every time it opens, wherever it was before. The place is not remembered, only the size the person gave it.
enum Placement {
    // `visible`: the part of the screen without the menu bar and the Dock. A window larger than that is made smaller to fit.
    static func frame(_ size: NSSize,in visible: NSRect) -> NSRect {
        let width = min(size.width,visible.width), height = min(size.height,visible.height)
        return NSRect(x:max(visible.minX,(visible.midX-width/2).rounded(.down)),y:visible.maxY-height,width:width,height:height)
    }
    // The screen with the window that has the keyboard, or with the menu bar in use when the app has none.
    @MainActor static var screenInUse: NSRect? { (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame }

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
