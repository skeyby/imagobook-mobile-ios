import AVFoundation
import UniformTypeIdentifiers
import SwiftUI
import OpenBookCore

/// Session configuration and blocking start/stop calls are serialized off the UI thread.
/// Only the preview layer uses the session on the main thread.
private final class CameraDriver: NSObject, AVCapturePhotoCaptureDelegate, AVCaptureFileOutputRecordingDelegate, @unchecked Sendable {
    enum Event: Sendable {
        case ready(ClosedRange<CGFloat>?), recording, failed(String), unavailable(String), captured(DraftMediaFile)
    }

    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "ImagoBook.camera")
    private let photos = AVCapturePhotoOutput()
    private let movies = AVCaptureMovieFileOutput()
    private var microphone: AVCaptureDeviceInput?
    private var rotation: AVCaptureDevice.RotationCoordinator?
    private var active = false
    private var pendingPhotoID: Int64?
    private let stream = AsyncStream<Event>.makeStream()
    var events: AsyncStream<Event> { stream.stream }

    private var device: AVCaptureDevice?
    #if os(iOS)
    private var zoomMultiplier: CGFloat = 1
    #elseif os(macOS)
    // Keep the layer alive when SwiftUI removes the view. Its deinit reconfigures
    // the session on the main thread, which stopRunning() may itself be waiting for.
    @MainActor private var previewLayer: AVCaptureVideoPreviewLayer?

    @MainActor func makePreviewLayer() -> AVCaptureVideoPreviewLayer {
        if let previewLayer { return previewLayer }
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspect
        previewLayer = layer
        return layer
    }
    #endif

    static func preferredCamera() -> AVCaptureDevice? {
        #if os(iOS)
        // Virtual cameras let AVFoundation switch lenses for zoom and close focus.
        let types: [AVCaptureDevice.DeviceType] = [
            .builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera
        ]
        for type in types {
            if let camera = AVCaptureDevice.default(type, for: .video, position: .back) { return camera }
        }
        #endif
        return AVCaptureDevice.default(for: .video)
    }

    func start() {
        queue.async { [self] in
            guard let camera = Self.preferredCamera(),
                  let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) else {
                stream.continuation.yield(.unavailable(L10n.text("camera.unavailable")))
                return
            }
            session.beginConfiguration()
            session.addInput(input)
            if session.canSetSessionPreset(.high) { session.sessionPreset = .high }
            if session.canAddOutput(photos) {
                session.addOutput(photos)
                photos.maxPhotoQualityPrioritization = .quality
            }
            if session.canAddOutput(movies) { session.addOutput(movies) }
            session.commitConfiguration()
            device = camera
            let range = configure(camera)
            rotation = AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: nil)
            session.startRunning()
            active = session.isRunning
            stream.continuation.yield(active ? .ready(range) : .unavailable(L10n.text("camera.startFailed")))
        }
    }

    private func configure(_ camera: AVCaptureDevice) -> ClosedRange<CGFloat>? {
        do { try camera.lockForConfiguration() } catch { return nil }
        defer { camera.unlockForConfiguration() }
        if camera.isFocusModeSupported(.continuousAutoFocus) { camera.focusMode = .continuousAutoFocus }
        if camera.isExposureModeSupported(.continuousAutoExposure) { camera.exposureMode = .continuousAutoExposure }
        #if os(iOS)
        if camera.isAutoFocusRangeRestrictionSupported { camera.autoFocusRangeRestriction = .none }
        // On a virtual camera the hardware minimum can correspond to 0.5×.
        if #available(iOS 18, *) {
            zoomMultiplier = camera.displayVideoZoomFactorMultiplier
        } else if camera.constituentDevices.contains(where: { $0.deviceType == .builtInUltraWideCamera }),
                  let first = camera.virtualDeviceSwitchOverVideoZoomFactors.first {
            zoomMultiplier = 1 / CGFloat(truncating: first)
        }
        let lower = camera.minAvailableVideoZoomFactor
        let upper = camera.maxAvailableVideoZoomFactor
        guard upper > lower, zoomMultiplier > 0 else { return nil }
        camera.videoZoomFactor = min(upper, max(lower, 1 / zoomMultiplier))
        return (lower * zoomMultiplier)...(upper * zoomMultiplier)
        #else
        return nil
        #endif
    }

    #if os(iOS)
    private func adjust(_ change: @escaping @Sendable (AVCaptureDevice) -> Void) {
        queue.async { [self] in
            guard active, let device else { return }
            do { try device.lockForConfiguration() } catch { return }
            defer { device.unlockForConfiguration() }
            change(device)
        }
    }

    func zoom(to factor: CGFloat) {
        adjust { [self] device in
            let requested = factor / zoomMultiplier
            device.videoZoomFactor = min(device.maxAvailableVideoZoomFactor, max(device.minAvailableVideoZoomFactor, requested))
        }
    }

    func focus(at point: CGPoint) {
        adjust { device in
            if device.isFocusPointOfInterestSupported {
                device.focusPointOfInterest = point
                if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
                else if device.isFocusModeSupported(.autoFocus) { device.focusMode = .autoFocus }
            }
            if device.isExposurePointOfInterestSupported, device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposurePointOfInterest = point
                device.exposureMode = .continuousAutoExposure
            }
        }
    }
    #endif

    func capture(video: Bool) {
        queue.async { [self] in
            let output: AVCaptureOutput = video ? movies : photos
            guard active, session.isRunning, let connection = output.connection(with: .video) else {
                stream.continuation.yield(.failed(L10n.text("camera.captureUnavailable")))
                return
            }
            if let angle = rotation?.videoRotationAngleForHorizonLevelCapture, connection.isVideoRotationAngleSupported(angle) {
                connection.videoRotationAngle = angle
            }
            if video {
                guard let device = AVCaptureDevice.default(for: .audio),
                      let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else {
                    stream.continuation.yield(.failed(L10n.text("camera.microphoneUnavailable")))
                    return
                }
                session.beginConfiguration()
                session.addInput(input)
                microphone = input
                session.commitConfiguration()
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).mov")
                movies.startRecording(to: url, recordingDelegate: self)
            } else {
                let codecs = photos.availablePhotoCodecTypes
                guard let codec = [AVVideoCodecType.hevc, .jpeg].first(where: codecs.contains) else {
                    stream.continuation.yield(.failed(L10n.text("camera.captureUnavailable")))
                    return
                }
                let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: codec])
                settings.photoQualityPrioritization = photos.maxPhotoQualityPrioritization
                pendingPhotoID = settings.uniqueID
                photos.capturePhoto(with: settings, delegate: self)
            }
        }
    }

    func endRecording() {
        queue.async { [self] in if movies.isRecording { movies.stopRecording() } }
    }

    func stop() {
        stream.continuation.finish()
        queue.async { [self] in
            active = false
            if movies.isRecording { movies.stopRecording() }
            session.stopRunning()
            #if os(macOS)
            DispatchQueue.main.async { [self] in
                previewLayer?.session = nil
                previewLayer = nil
            }
            #endif
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let id = photo.resolvedSettings.uniqueID
        let data = error == nil ? photo.fileDataRepresentation() : nil
        queue.async { [self] in finishPhoto(id: id, data: data) }
    }

    // A capture can terminate before the processing callback arrives.
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor settings: AVCaptureResolvedPhotoSettings, error: Error?) {
        let id = settings.uniqueID
        queue.async { [self] in finishPhoto(id: id, data: nil) }
    }

    private func finishPhoto(id: Int64, data: Data?) {
        guard active, pendingPhotoID == id else { return }
        pendingPhotoID = nil
        guard let data, let source = CGImageSourceCreateWithData(data as CFData, nil),
              let identifier = CGImageSourceGetType(source), let type = UTType(identifier as String),
              let ext = type.preferredFilenameExtension, let mime = type.preferredMIMEType else {
            stream.continuation.yield(.failed(L10n.text("camera.photoFailed")))
            return
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).\(ext)")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            try data.write(to: url, options: .atomic)
            stream.continuation.yield(.captured(try DraftMediaFile(copying: url, mimeType: mime)))
        } catch { stream.continuation.yield(.failed(error.localizedDescription)) }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        stream.continuation.yield(.recording)
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo url: URL, from connections: [AVCaptureConnection], error: Error?) {
        let successful = error == nil || (error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool == true
        queue.async { [self] in
            defer { try? FileManager.default.removeItem(at: url) }
            #if os(macOS)
            // A late recording callback must not reconfigure a stopped session
            // while the main thread is disconnecting its preview.
            guard active else { return }
            #endif
            if let microphone {
                session.removeInput(microphone)
                self.microphone = nil
            }
            guard active, successful else {
                stream.continuation.yield(.failed(L10n.text("camera.interrupted")))
                return
            }
            do { stream.continuation.yield(.captured(try DraftMediaFile(copying: url, mimeType: "video/quicktime"))) }
            catch { stream.continuation.yield(.failed(error.localizedDescription)) }
        }
    }
}

#if os(iOS)
private struct CameraPreview: UIViewRepresentable {
    final class Surface: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        var onFocus: ((CGPoint) -> Void)?
        var onPinch: ((CGFloat) -> Void)?
        private lazy var marker: UIView = {
            let view = UIView(frame: CGRect(x: 0, y: 0, width: 60, height: 60))
            view.isUserInteractionEnabled = false
            view.layer.borderColor = UIColor.systemYellow.cgColor
            view.layer.borderWidth = 1.5
            view.layer.cornerRadius = 6
            addSubview(view)
            return view
        }()

        @objc func tap(_ gesture: UITapGestureRecognizer) {
            let location = gesture.location(in: self)
            let videoRect = preview.layerRectConverted(fromMetadataOutputRect: CGRect(x: 0, y: 0, width: 1, height: 1))
            guard videoRect.contains(location) else { return }
            let point = preview.captureDevicePointConverted(fromLayerPoint: location)
            guard (0...1).contains(point.x), (0...1).contains(point.y) else { return }
            onFocus?(point)
            marker.center = location
            marker.layer.removeAllAnimations()
            marker.alpha = 1
            UIView.animate(withDuration: 0.3, delay: 0.65, options: [.allowUserInteraction]) {
                self.marker.alpha = 0
            }
        }

        @objc func pinch(_ gesture: UIPinchGestureRecognizer) {
            guard gesture.state == .changed else { return }
            onPinch?(gesture.scale)
            gesture.scale = 1
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard let device = (preview.session?.inputs.first as? AVCaptureDeviceInput)?.device,
                  let connection = preview.connection else { return }
            let angle = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: preview).videoRotationAngleForHorizonLevelPreview
            if connection.videoRotationAngle != angle, connection.isVideoRotationAngleSupported(angle) {
                connection.videoRotationAngle = angle
            }
        }
    }
    let driver: CameraDriver
    let onPinch: (CGFloat) -> Void
    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.clipsToBounds = true
        view.preview.session = driver.session
        view.onFocus = driver.focus(at:)
        if let device = (driver.session.inputs.first as? AVCaptureDeviceInput)?.device,
           device.isFocusPointOfInterestSupported || device.isExposurePointOfInterestSupported {
            view.addGestureRecognizer(UITapGestureRecognizer(target: view, action: #selector(Surface.tap(_:))))
        }
        view.addGestureRecognizer(UIPinchGestureRecognizer(target: view, action: #selector(Surface.pinch(_:))))
        view.preview.videoGravity = .resizeAspect
        return view
    }
    func updateUIView(_ uiView: Surface, context: Context) {
        uiView.onPinch = onPinch
    }
}
#else
private struct CameraPreview: NSViewRepresentable {
    let driver: CameraDriver
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.layer = driver.makePreviewLayer()
        view.wantsLayer = true
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
#endif

struct PostCamera: View {
    @Binding var busy: Bool
    let landscape: Bool
    let onLibrary: () -> Void
    let onCapture: (DraftMediaFile) -> Void
    @State private var driver = CameraDriver()
    @State private var ready = false
    @State private var zoomRange: ClosedRange<CGFloat>?
    @State private var zoom: CGFloat = 1
    @State private var recording = false
    @State private var video = false
    @State private var message: String?
    @Environment(\.scenePhase) private var phase

    var body: some View {
        // Keep the preview and capture session alive across rotations.
        let layout = landscape ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 16))
        layout {
            ZStack {
                Color.black
                if ready {
                    #if os(iOS)
                    CameraPreview(driver: driver) { changeZoom(zoom * $0) }
                        .overlay(alignment: .bottom) {
                            if let zoomRange {
                                let controls = zoomControls(zoomRange).padding(.bottom, 8)
                                if landscape {
                                    // Keep the zoom pill inside the landscape picture when letterboxed.
                                    Color.clear.aspectRatio(16.0 / 9, contentMode: .fit)
                                        .allowsHitTesting(false)
                                        .overlay(alignment: .bottom) { controls }
                                        .frame(maxHeight: .infinity)
                                } else {
                                    controls
                                }
                            }
                        }
                        .allowsHitTesting(!busy || recording)
                    #else
                    CameraPreview(driver: driver)
                    #endif
                }
                if let message {
                    Text(message).multilineTextAlignment(.center).foregroundStyle(.white)
                        .padding().background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 12))
                        .padding()
                } else if !ready || (busy && !recording) { ProgressView().tint(.white) }
            }
            .overlay(alignment: .topTrailing) {
                if landscape && recording {
                    recordingIndicator.allowsHitTesting(false)
                }
            }
            if landscape {
                VStack(spacing: 24) {
                    modePicker.frame(height: 52)
                    shutterButton
                    libraryButton.frame(height: 52)
                }
                .frame(width: 156)
                .padding(.horizontal, 12)
            } else {
                modePicker
                HStack(spacing: 24) {
                    libraryButton
                    shutterButton
                    recordingIndicator
                }.padding(.bottom, 20)
            }
        }
        .task {
            guard CameraDriver.preferredCamera() != nil else {
                message = L10n.text("camera.pickInstead")
                return
            }
            guard await AVCaptureDevice.requestAccess(for: .video) else {
                message = L10n.text("camera.denied")
                return
            }
            guard !Task.isCancelled else { return }
            driver.start()
            for await event in driver.events {
                guard !Task.isCancelled else { break }
                busy = false
                switch event {
                case .ready(let range):
                    zoomRange = range
                    if let range { zoom = min(range.upperBound, max(range.lowerBound, 1)) }
                    ready = true
                case .recording:
                    busy = true
                    if phase == .background { driver.endRecording() }
                    else { recording = true }
                case .failed(let reason): recording = false; message = reason
                case .unavailable(let reason): ready = false; message = reason
                case .captured(let file): recording = false; onCapture(file); return
                }
            }
        }
        .onChange(of: phase) { _, value in
            if value == .background && recording { driver.endRecording() }
        }
        .onDisappear { driver.stop() }
    }

    private var modePicker: some View {
        Picker(L10n.text("camera.mode"), selection: $video) {
            Text(L10n.text("media.photo")).tag(false)
            Text(L10n.text("media.video")).tag(true)
        }
        .pickerStyle(.segmented).frame(maxWidth: 240)
        .disabled(recording || busy || !ready)
    }

    private var libraryButton: some View {
        Button(action: onLibrary) {
            Image(systemName: "photo.on.rectangle").font(.title2)
        }
        .buttonStyle(FeedCircleButtonStyle.profile)
        .accessibilityLabel(L10n.text("camera.library"))
        .accessibilityIdentifier("compose-library")
        .disabled(recording || busy)
    }

    private var shutterButton: some View {
        Button(action: shutter) {
            ZStack {
                Circle().strokeBorder(.primary, lineWidth: 3)
                if recording {
                    RoundedRectangle(cornerRadius: 6).fill(.red).frame(width: 30, height: 30)
                } else { Circle().fill(video ? Color.red : Color.primary).padding(7) }
            }.frame(width: 76, height: 76)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(recording ? L10n.text("camera.stop") : video ? L10n.text("camera.record") : L10n.text("camera.take"))
        .disabled(!ready || (busy && !recording))
        .opacity(ready ? 1 : 0.3)
    }

    private var recordingIndicator: some View {
        Group {
            if recording { Image(systemName: "record.circle").foregroundStyle(.red) }
            else { Color.clear }
        }.frame(width: 52, height: 52).accessibilityHidden(true)
    }

    #if os(iOS)
    private func changeZoom(_ factor: CGFloat) {
        guard let zoomRange, factor.isFinite else { return }
        let value = min(zoomRange.upperBound, max(zoomRange.lowerBound, factor))
        guard value != zoom else { return }
        zoom = value
        driver.zoom(to: value)
    }

    private func zoomControls(_ range: ClosedRange<CGFloat>) -> some View {
        let label = Double(zoom).formatted(.number.precision(.fractionLength(0...1))) + "×"
        return HStack(spacing: 0) {
            Button { changeZoom(zoom / 1.25) } label: {
                Image(systemName: "minus").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(L10n.text("camera.zoomOut"))
            .disabled(zoom <= range.lowerBound)
            Button { changeZoom(1) } label: {
                Text(label).monospacedDigit().frame(minWidth: 54, minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(L10n.text("image.reset"))
            .accessibilityValue(label)
            Button { changeZoom(zoom * 1.25) } label: {
                Image(systemName: "plus").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(L10n.text("camera.zoomIn"))
            .disabled(zoom >= range.upperBound)
        }
        .font(.subheadline.weight(.semibold))
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .background(.black.opacity(0.65), in: Capsule())
    }
    #endif

    private func shutter() {
        message = nil
        busy = true
        if recording { recording = false; driver.endRecording(); return }
        if !video { driver.capture(video: false); return }
        Task {
            guard await AVCaptureDevice.requestAccess(for: .audio) else {
                busy = false
                message = L10n.text("camera.microphoneDenied")
                return
            }
            guard phase != .background else { busy = false; return }
            driver.capture(video: true)
        }
    }
}
