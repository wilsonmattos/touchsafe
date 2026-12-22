import SwiftUI
import UIKit

@main struct TouchSafeApp: App {
    @State private var model = Self.make()
    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .background(WindowFinder { Cover.shared.attach(to:$0,model) })
                .onOpenURL { model.receive($0) }           // a card or a share, from AirDrop, Files, Mail or Messages
                .task { await model.start() }
        }
    }
    @MainActor private static func make() -> AppModel {
        Device.now = UIDevice.current.userInterfaceIdiom == .pad ? .pad : .phone       // before anything has words
        return AppModel(.current,phone:.live)
    }
}
