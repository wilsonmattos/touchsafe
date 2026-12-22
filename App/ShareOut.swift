import SwiftUI

// A card or a share on its way to a person: the system's share sheet with that one file, at the place of this view. Nothing
// is drawn here. The Mac has its own in Mac/PeopleWays.swift, with the same name and the same report: how the sending ended,
// once it did, and what closes the panel first.
struct ShareOut: View {
    let file: URL
    let done: @MainActor (_ end: SendEnd,_ closePanel: (@escaping @MainActor () -> Void) -> Void) -> Void
    var body: some View {
        Color.clear.frame(height:0).accessibilityHidden(true)
            .background { FileSheet(file:file) { activity,completed,closePanel in if let end = SendEnd(activity:activity,completed:completed) { done(end,closePanel) } } }
    }
}
