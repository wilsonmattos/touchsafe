import AVFoundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// The one file that knows the real vault, the clipboard and the camera's permission.
extension Services {
    @MainActor static var current: Services {
        // The simulator never opens a vault: it has no Secure Enclave.
        #if DEBUG && targetEnvironment(simulator)
        var made = Services.demo(Demo.scenario)
        if Demo.quiet { made.text = QuietReader() }
        return made
        #else
        return Services(vault:DeviceVaultService(cloud:.live,share:ShareDevice.live),pictures:ImagePictureCleaner(),cloud:CloudBox.live,share:ShareDevice.live)
        #endif
    }
}

extension PhoneActions {
    @MainActor static var live: PhoneActions {
        var actions = PhoneActions()
        // Apple's Universal Clipboard may carry a card number to a nearby Mac, unless localOnly says no.
        // iOS itself removes the copy after 30 seconds, also when the app is closed by then. The two
        // marks ask a Mac's clipboard manager not to record it, in case they travel along.
        actions.copy = { text,reach in
            let mark = Data([1])
            UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier:text,"org.nspasteboard.ConcealedType":mark,"org.nspasteboard.TransientType":mark]],
                                          options:[.localOnly:reach == .thisDevice,.expirationDate:Date().addingTimeInterval(30)])
        }
        actions.copyPicture = { jpeg in
            let mark = Data([1])
            UIPasteboard.general.setItems([[UTType.jpeg.identifier:jpeg,"org.nspasteboard.ConcealedType":mark,"org.nspasteboard.TransientType":mark]],
                                          options:[.localOnly:false,.expirationDate:Date().addingTimeInterval(30)])
        }
        actions.eraseLeftovers = { Leftovers.erase(in:FileManager.default.temporaryDirectory); Leftovers.eraseInbox() }
        actions.feel = { UINotificationFeedbackGenerator().notificationOccurred($0 == .done ? .success : .warning) }
        actions.keepRunning = { name in
            let time = BackgroundTime(name)
            return { time.end() }
        }
        actions.openSettings = {
            if let url = URL(string:UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        }
        #if DEBUG
        // A simulator has no camera, so there a drawn one takes its place.
        if Demo.camera {
            actions.camera = { Demo.view == .missing ? nil : DemoCamera(Demo.view) }
            actions.mayUseCamera = { Demo.view != .refused }
            return actions
        }
        #endif
        actions.camera = { LiveCamera() }
        // Waits for the person, so without a limit.
        actions.mayUseCamera = { await AVCaptureDevice.requestAccess(for:.video) }
        return actions
    }
}

// iOS stops the app for good when this time is not handed back, so it ends
// once, by whichever comes first: the work or the limit.
@MainActor private final class BackgroundTime {
    private var id = UIBackgroundTaskIdentifier.invalid
    init(_ name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName:name) { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
    }
    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
