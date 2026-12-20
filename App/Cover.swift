import Observation
import SwiftUI
import UIKit

// The cover and the lock screen, in a window above everything else. An ordinary
// overlay would leave sheets, alerts and the keyboard in view.
//
// It follows the scene itself instead of SwiftUI's scenePhase, because the
// cover has to be there before iOS takes the picture for the app switcher.
@MainActor final class Cover {
    static let shared = Cover()
    private var model: AppModel?
    private weak var main: UIWindow?
    private var window: UIWindow?
    private var listeners: [NSObjectProtocol] = []
    private init() {}

    func attach(to main: UIWindow,_ model: AppModel) {
        guard self.main !== main, let scene = main.windowScene else { return }
        self.main = main
        self.model = model
        let window = UIWindow(windowScene:scene)
        window.windowLevel = .alert+1
        window.backgroundColor = Theme.paperUI      // opaque even before the first drawing
        window.rootViewController = UIHostingController(rootView:CoverView().environment(model))
        self.window = window
        main.tintColor = Theme.accentUI
        window.tintColor = Theme.accentUI
        let touches = TouchWatcher { [weak model] in model?.touched() }
        main.addGestureRecognizer(touches)
        if Device.isPad {       // somebody who reads with a pointer is there, too
            let pointer = UIHoverGestureRecognizer(target:touches,action:#selector(TouchWatcher.moved))
            pointer.delegate = touches
            main.addGestureRecognizer(pointer)
        }
        listen(scene)
        // Recording, mirroring and AirPlay are one and the same here. The window hears of it before anything is drawn again.
        watch = main.registerForTraitChanges([UITraitSceneCaptureState.self]) { [weak self] (main: UIWindow,_) in self?.look(at:main) }
        look(at:main)
        #if DEBUG
        DemoRecording.listen { [weak self] in self?.model?.recorded($0); self?.show() }
        DemoFaceSheet.moved = { [weak self] in self?.model?.moved(to:$0); self?.show() }      // as the scene's own news does, see listen
        #endif
        switch scene.activationState {
        case .foregroundActive: model.moved(to:.active)
        case .background: model.moved(to:.background)
        default: model.moved(to:.inactive)
        }
        follow()
    }
    private var watch: (any UITraitChangeRegistration)?
    private func look(at main: UIWindow) {
        model?.recorded(main.traitCollection.sceneCaptureState == .active)
        show()
    }
    private func listen(_ scene: UIWindowScene) {
        let center = NotificationCenter.default
        listeners.forEach(center.removeObserver)
        func on(_ name: Notification.Name,_ object: Any?,_ action: @escaping @MainActor () -> Void) {
            listeners.append(center.addObserver(forName:name,object:object,queue:nil) { _ in
                MainActor.assumeIsolated { action() }
            })
        }
        listeners = []
        for (name,state) in [(UIScene.didActivateNotification,AppScene.active),(UIScene.willDeactivateNotification,.inactive),
                             (UIScene.didEnterBackgroundNotification,.background)] {
            on(name,scene) { [weak self] in
                self?.model?.moved(to:state)
                self?.show()
            }
        }
        // Keys and VoiceOver never touch the app's window, but somebody is there.
        for name in [UITextField.textDidChangeNotification,UITextView.textDidChangeNotification,UIAccessibility.elementFocusedNotification] {
            on(name,nil) { [weak self] in self?.model?.touched() }
        }
    }
    // Runs again after every change of what it read.
    private func follow() {
        withObservationTracking { show() } onChange: { [weak self] in
            Task { @MainActor in self?.follow() }
        }
    }
    private func show() {
        guard let model = model, let window = window, let main = main else { return }
        // On the windows and not on a view, so that sheets and the lock screen follow it, too.
        let style: UIUserInterfaceStyle = switch model.look { case .system: .unspecified; case .light: .light; case .dark: .dark }
        for each in [main,window] where each.overrideUserInterfaceStyle != style { each.overrideUserInterfaceStyle = style }
        let needed = model.showsCover
        guard window.isHidden == needed else { return }
        if needed { main.endEditing(true) }                 // the keyboard would stay above the cover
        else if window.isKeyWindow { main.makeKey() }
        window.isHidden = !needed                           // a hidden window lets every touch through
        if needed && Device.isPad { window.makeKey() }      // or a keyboard still works on the page behind it
        main.accessibilityElementsHidden = needed
        if needed { window.layoutIfNeeded() }
        UIAccessibility.post(notification:.screenChanged,argument:nil)
    }
}

private struct CoverView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Group { if model.showsLock { DoorView() } else if model.tellsRecording { RecordedView() } else { DoorView.closed } }.messages(when:model.showsCover)
    }
}

// Why everything is hidden, for whoever holds the device. It can be seen in the recording as well, so it says nothing else.
private struct RecordedView: View {
    @Environment(\.dynamicTypeSize) private var size
    static let title = "This screen is being recorded or shown elsewhere", text = "TouchSafe hides everything until that ends. Stop the recording or mirroring, and you can go on where you were."
    var body: some View {
        GeometryReader { space in
            ScrollView {
                VStack(spacing:28) {
                    if !size.isAccessibilitySize { Image(systemName:"rectangle.inset.filled.badge.record").font(.system(size:74,weight:.light)).foregroundStyle(Theme.accent).accessibilityHidden(true) }
                    VStack(spacing:12) {
                        Text(Self.title).font(.title.bold()).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                        Text(Self.text).font(.title3).foregroundStyle(Theme.soft)
                    }
                    .multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
                }
                .padding(24).frame(maxWidth:520).frame(maxWidth:.infinity,minHeight:space.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Ground())
        .onAppear { AccessibilityNotification.Announcement(Self.title+". "+Self.text).post() }
    }
}

#if DEBUG
// A simulator is never recorded as far as it knows, so a test says so from outside, also while the app is in use.
@MainActor private enum DemoRecording {
    private static var changed: (@MainActor (Bool) -> Void)?
    static func listen(_ changed: @escaping @MainActor (Bool) -> Void) {
        self.changed = changed
        let center = CFNotificationCenterGetDarwinNotifyCenter(), name = "com.rapidcrush.touchsafe.demo.recording."
        CFNotificationCenterAddObserver(center,nil,{ _,_,_,_,_ in DispatchQueue.main.async { MainActor.assumeIsolated { DemoRecording.changed?(true) } } },(name+"on") as CFString,nil,.deliverImmediately)
        CFNotificationCenterAddObserver(center,nil,{ _,_,_,_,_ in DispatchQueue.main.async { MainActor.assumeIsolated { DemoRecording.changed?(false) } } },(name+"off") as CFString,nil,.deliverImmediately)
    }
}
#endif

// Sees that somebody touched the screen. It never takes a touch away from a button.
private final class TouchWatcher: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private let seen: () -> Void
    init(_ seen: @escaping () -> Void) {
        self.seen = seen
        super.init(target:nil,action:nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }
    @objc func moved() { seen() }
    override func touchesBegan(_ touches: Set<UITouch>,with event: UIEvent) {
        seen()
        state = .failed
    }
    func gestureRecognizer(_ recognizer: UIGestureRecognizer,shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

// SwiftUI does not say which window a view is in. A plain view does.
struct WindowFinder: UIViewRepresentable {
    let found: @MainActor (UIWindow) -> Void
    func makeUIView(context: Context) -> Finder { Finder(found) }
    func updateUIView(_ view: Finder,context: Context) {}
    final class Finder: UIView {
        private let found: @MainActor (UIWindow) -> Void
        init(_ found: @escaping @MainActor (UIWindow) -> Void) {
            self.found = found
            super.init(frame:.zero)
            isUserInteractionEnabled = false
        }
        required init?(coder: NSCoder) { nil }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window = window { found(window) }
        }
    }
}
