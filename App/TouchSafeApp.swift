import SwiftUI
import UIKit

@main struct TouchSafeApp: App {
    @State private var model = Self.make()
    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .background(WindowFinder { Cover.shared.attach(to:$0,model) })
                .task { await model.start() }
                .onOpenURL { model.entryArrived($0) }          // a shared entry, from AirDrop, Mail or Files
        }
    }
    @MainActor private static func make() -> AppModel {
        Device.now = UIDevice.current.userInterfaceIdiom == .pad ? .pad : .phone       // before anything has words
        return AppModel(.current,phone:.live)
    }
}
