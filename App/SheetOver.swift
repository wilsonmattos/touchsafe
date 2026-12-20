import SwiftUI

// A page of a screen that the Mac shows, too. On the iPhone and the iPad it covers the whole screen, so nothing of the page
// behind it shows at the top; on the Mac it has to stay inside the window, see Mac/StandIns.swift.
extension View {
    func sheetOver<Item: Identifiable,Page: View>(item: Binding<Item?>,@ViewBuilder content: @escaping (Item) -> Page) -> some View { fullScreenCover(item:item,content:content) }
}
