import SwiftUI

// A sheet of a screen that the Mac shows, too. There it has to stay inside the window, see Mac/StandIns.swift.
extension View {
    func sheetOver<Item: Identifiable,Page: View>(item: Binding<Item?>,@ViewBuilder content: @escaping (Item) -> Page) -> some View { sheet(item:item,content:content) }
}
