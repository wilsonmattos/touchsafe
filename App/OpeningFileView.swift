import SwiftUI

// What stands in front of the list from the unlock until the page of a share or a card that opened the app is up, so that the
// list never sits there waiting. Plain on purpose: it says nothing about the file. The same on the iPhone, the iPad and the Mac.
struct OpeningFileView: View {
    var body: some View {
        ZStack {
            Theme.paper.ignoresSafeArea()
            WorkingLabel("Opening the file securely…",alignment:.center).padding(24)
        }
        .transition(.identity)
        .accessibilityAddTraits(.isModal)
    }
}
