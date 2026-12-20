import AVFoundation
import SwiftUI
import UIKit

// What the camera sees, drawn by the system straight from the camera. The app keeps none of it.
struct CameraPicture: View {
    let camera: any ScanCamera, size: CGSize
    var body: some View {
        #if DEBUG
        if let demo = camera as? DemoCamera { DemoPicture(camera:demo,size:size) } else { live }
        #else
        live
        #endif
    }
    @ViewBuilder private var live: some View { if let camera = camera as? LiveCamera { CameraLayer(camera:camera) } }
}

#if DEBUG
private struct DemoPicture: View {
    let camera: DemoCamera, size: CGSize
    var body: some View {
        ZStack { if let frame = camera.frame { Image(decorative:frame,scale:1).resizable().scaledToFill() } }
            .frame(width:size.width,height:size.height).clipped()
            .onChange(of:size,initial:true) { camera.wide = size.width > size.height && Device.isPad }
    }
}
#endif

private struct CameraLayer: UIViewRepresentable {
    let camera: LiveCamera
    func makeUIView(context: Context) -> Holder { Holder(camera) }
    func updateUIView(_ view: Holder,context: Context) {}
    static func dismantleUIView(_ view: Holder,coordinator: ()) { view.preview.session = nil }
    final class Holder: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }        // layerClass says so
        private let camera: LiveCamera
        init(_ camera: LiveCamera) {
            self.camera = camera
            super.init(frame:.zero)
            preview.videoGravity = .resizeAspectFill
            preview.session = camera.session
        }
        required init?(coder: NSCoder) { nil }
        // Upright however the iPad is held. From the window and not from gravity, which says nothing
        // about a phone that is held flat above a table.
        private var watch: NSKeyValueObservation?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            watch = window?.windowScene?.observe(\.effectiveGeometry,options:[.initial,.new]) { [weak self] scene,_ in
                MainActor.assumeIsolated { self?.turn(scene.effectiveGeometry.interfaceOrientation) }
            }
        }
        private func turn(_ way: UIInterfaceOrientation) {
            let angle: CGFloat = switch way { case .landscapeRight: 0; case .landscapeLeft: 180; case .portraitUpsideDown: 270; default: 90 }
            if let shown = preview.connection, shown.isVideoRotationAngleSupported(angle) { shown.videoRotationAngle = angle }
            camera.turn(angle)
        }
    }
}

// The camera of the iPhone or iPad. Pictures are asked for as data, and no output here can write a file.
// Everything about the session happens on its own thread, because starting and stopping it take a moment.
@MainActor final class LiveCamera: ScanCamera {
    nonisolated(unsafe) let session = AVCaptureSession()
    private let device: AVCaptureDevice, desk: Desk
    private var listeners: [NSObjectProtocol] = []
    let hasLight: Bool

    // nil when there is no camera, or a rule on the device turns it off.
    init?() {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera,for:.video,position:.back) else { return nil }
        self.device = device
        hasLight = device.hasTorch
        desk = Desk(session,device)
    }
    func start(_ look: @escaping @Sendable (CGImage,TimeInterval,Bool) -> Void,trouble: @escaping @MainActor (CameraTrouble?) -> Void) {
        listen(trouble)
        desk.start(look) { trouble(.stopped) }
    }
    func stop() {
        listeners.forEach(NotificationCenter.default.removeObserver); listeners = []
        desk.stop()
    }
    func take() async throws -> Data { try await desk.take() }
    func light(_ on: Bool) { desk.light(on) }

    private func listen(_ trouble: @escaping @MainActor (CameraTrouble?) -> Void) {
        let center = NotificationCenter.default
        listeners.forEach(center.removeObserver)
        func on(_ name: Notification.Name,_ action: @escaping @MainActor (Notification) -> Void) {
            listeners.append(center.addObserver(forName:name,object:session,queue:.main) { note in
                nonisolated(unsafe) let note = note
                MainActor.assumeIsolated { action(note) }
            })
        }
        listeners = []
        on(AVCaptureSession.wasInterruptedNotification) { note in
            let reason = (note.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int).flatMap(AVCaptureSession.InterruptionReason.init)
            switch reason {
            case .videoDeviceNotAvailableInBackground: break            // the cover is there already
            case .videoDeviceInUseByAnotherClient: trouble(.inUse)
            case .videoDeviceNotAvailableWithMultipleForegroundApps: trouble(.beside)
            default: trouble(.stopped)
            }
        }
        on(AVCaptureSession.interruptionEndedNotification) { _ in trouble(nil) }
        on(AVCaptureSession.runtimeErrorNotification) { _ in trouble(.stopped) }
    }
    func turn(_ angle: CGFloat) { desk.turn(angle) }
    func fit(_ across: CGFloat) { desk.fit(across) }

    // What runs on the camera's own thread.
    private final class Desk: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
        private let session: AVCaptureSession, device: AVCaptureDevice
        private let queue = DispatchQueue(label:"com.rapidcrush.touchsafe.camera",qos:.userInitiated), eyes = DispatchQueue(label:"com.rapidcrush.touchsafe.camera.look",qos:.userInitiated)
        private let frames = AVCaptureVideoDataOutput(), photo = AVCapturePhotoOutput()
        private let lock = NSLock()
        private var ready = false, angle: CGFloat = 90, last: TimeInterval = 0
        private var across = ScanShape.card.width         // millimeters to be seen across, on `queue` only
        private var look: (@Sendable (CGImage,TimeInterval,Bool) -> Void)?
        private var waiting: CheckedContinuation<Data,Error>?, request = 0
        init(_ session: AVCaptureSession,_ device: AVCaptureDevice) { self.session = session; self.device = device }

        func start(_ look: @escaping @Sendable (CGImage,TimeInterval,Bool) -> Void,failed: @escaping @MainActor () -> Void) {
            lock.withLock { self.look = look }
            queue.async { [self] in
                guard ready || prepare() else { Task { @MainActor in failed() }; return }
                // Stopped again before this had its turn.
                if lock.withLock({ self.look != nil }), !session.isRunning { session.startRunning() }
            }
        }
        func stop() {
            // Nothing gets through from here on, also while the session is still ending.
            let left = lock.withLock { () -> CheckedContinuation<Data,Error>? in look = nil; defer { waiting = nil }; return waiting }
            left?.resume(throwing:CancellationError())
            queue.async { [self] in
                // Wanted again meanwhile, such as for the next side.
                if lock.withLock({ look == nil }), session.isRunning { session.stopRunning() }
            }
        }
        private func prepare() -> Bool {
            guard connect() else { return false }
            // Only now the camera has settled on its format, and everything here depends on that.
            // About 12 million pixels: more take longer, and a hand moves meanwhile.
            let sizes = device.activeFormat.supportedMaxPhotoDimensions.sorted { Int($0.width)*Int($0.height) < Int($1.width)*Int($1.height) }
            if let size = sizes.first(where:{ Int($0.width)*Int($0.height) >= 11_000_000 }) ?? sizes.last { photo.maxPhotoDimensions = size }
            aim()
            turnOutputs()
            ready = true
            return true
        }
        private func connect() -> Bool {
            session.beginConfiguration()
            defer { session.commitConfiguration() }
            // A second try after a failed one starts from nothing.
            session.inputs.forEach(session.removeInput); session.outputs.forEach(session.removeOutput)
            session.sessionPreset = .photo
            guard let input = try? AVCaptureDeviceInput(device:device), session.canAddInput(input), session.canAddOutput(frames), session.canAddOutput(photo) else { return false }
            session.addInput(input); session.addOutput(frames); session.addOutput(photo)
            if session.isMultitaskingCameraAccessSupported { session.isMultitaskingCameraAccessEnabled = true }     // then it also runs beside other apps
            frames.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA]
            frames.alwaysDiscardsLateVideoFrames = true
            frames.setSampleBufferDelegate(self,queue:eyes)
            photo.maxPhotoQualityPrioritization = .balanced
            if photo.isZeroShutterLagSupported { photo.isZeroShutterLagEnabled = true }         // the moment that was judged, not the one after it
            if photo.isAutoDeferredPhotoDeliverySupported { photo.isAutoDeferredPhotoDeliveryEnabled = false }  // that would need the photo library
            return true
        }
        // Close things are sharp only from some distance on. So the picture is enlarged until a card fills
        // it at that distance, and nobody has to come nearer than the lens can see.
        private func aim() {
            guard (try? device.lockForConfiguration()) != nil else { return }
            defer { device.unlockForConfiguration() }
            if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            if device.isAutoFocusRangeRestrictionSupported { device.autoFocusRangeRestriction = .near }
            if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
            // A short exposure stops a trembling hand. The camera makes up for it with more gain.
            let short = CMTime(value:1,timescale:120)
            if short > device.activeFormat.minExposureDuration, short < device.activeFormat.maxExposureDuration { device.activeMaxExposureDuration = short }
            let nearest = CGFloat(device.minimumFocusDistance)      // millimeters, or -1
            guard nearest > 0 else { return }
            // Upright the picture is as wide as its short side. The card takes 80 percent of it.
            let half = tan(CGFloat(device.activeFormat.videoFieldOfView)/2 * .pi/180), seen = 2*nearest*half*0.75
            let zoom = min(max(1,0.8*seen/across),3,device.activeFormat.videoMaxZoomFactor)
            device.videoZoomFactor = max(device.minAvailableVideoZoomFactor,zoom)
        }
        func turn(_ angle: CGFloat) { queue.async { [self] in self.angle = angle; if ready { turnOutputs() } } }
        // A page needs less enlarging than a card, or it would only fit far above the table.
        func fit(_ across: CGFloat) { queue.async { [self] in guard self.across != across else { return }; self.across = across; if ready { aim() } } }
        private func turnOutputs() {
            for way in [frames.connection(with:.video),photo.connection(with:.video)].compactMap({ $0 }) where way.isVideoRotationAngleSupported(angle) { way.videoRotationAngle = angle }
        }
        func light(_ on: Bool) {
            queue.async { [self] in
                guard device.hasTorch, device.isTorchAvailable, (try? device.lockForConfiguration()) != nil else { return }
                defer { device.unlockForConfiguration() }
                // Half as bright as it can: enough for a card, with less of it thrown back.
                if on { try? device.setTorchModeOn(level:0.5) } else { device.torchMode = .off }
            }
        }

        func captureOutput(_ output: AVCaptureOutput,didOutput sample: CMSampleBuffer,from connection: AVCaptureConnection) {
            let at = sample.presentationTimeStamp.seconds
            guard at-last >= 0.07, let look = lock.withLock({ self.look }), let pixels = sample.imageBuffer, let image = Self.image(pixels) else { return }
            last = at
            // At the end of what it can do, and still too dark.
            let strained = device.iso >= device.activeFormat.maxISO*0.95 && device.exposureTargetOffset < -1
            look(image,at,strained)
        }
        private static func image(_ pixels: CVPixelBuffer) -> CGImage? {
            CVPixelBufferLockBaseAddress(pixels,.readOnly)
            defer { CVPixelBufferUnlockBaseAddress(pixels,.readOnly) }
            guard let base = CVPixelBufferGetBaseAddress(pixels), let space = CGColorSpace(name:CGColorSpace.sRGB) else { return nil }
            let info = CGImageAlphaInfo.noneSkipFirst.rawValue|CGBitmapInfo.byteOrder32Little.rawValue
            return CGContext(data:base,width:CVPixelBufferGetWidth(pixels),height:CVPixelBufferGetHeight(pixels),bitsPerComponent:8,
                             bytesPerRow:CVPixelBufferGetBytesPerRow(pixels),space:space,bitmapInfo:info)?.makeImage()
        }

        // The camera answers every request, also with an error. Should it not, stop() ends the wait, and so does this limit.
        func take() async throws -> Data {
            try await withCheckedThrowingContinuation { next in
                let mine = lock.withLock { () -> Int? in if waiting != nil || look == nil { return nil }; waiting = next; request += 1; return request }
                guard let mine = mine else { next.resume(throwing:CancellationError()); return }
                queue.async { [self] in
                    guard session.isRunning else { answer(.failure(Straight.Failed())); return }
                    let settings = AVCapturePhotoSettings(format:[AVVideoCodecKey:AVVideoCodecType.jpeg])
                    settings.maxPhotoDimensions = photo.maxPhotoDimensions
                    settings.photoQualityPrioritization = .balanced
                    settings.flashMode = .off       // the steady light of the button shows before how it will look
                    photo.capturePhoto(with:settings,delegate:self)
                }
                queue.asyncAfter(deadline:.now()+8) { [weak self] in self?.answer(.failure(Straight.Failed()),only:mine) }
            }
        }
        private func answer(_ result: Result<Data,Error>,only mine: Int? = nil) {
            let next = lock.withLock { () -> CheckedContinuation<Data,Error>? in
                if let mine = mine, mine != request { return nil }
                defer { waiting = nil }
                return waiting
            }
            next?.resume(with:result)
        }
        func photoOutput(_ output: AVCapturePhotoOutput,didFinishProcessingPhoto photo: AVCapturePhoto,error: Error?) {
            if let data = photo.fileDataRepresentation(), error == nil { answer(.success(data)) } else { answer(.failure(error ?? Straight.Failed())) }
        }
    }
}
