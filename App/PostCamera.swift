import AVFoundation
import SwiftUI
import OpenBookCore

/// Session configuration and blocking start/stop calls are serialized off the UI thread.
/// Only the preview layer uses the session on the main thread.
private final class CameraDriver: NSObject, AVCapturePhotoCaptureDelegate, AVCaptureFileOutputRecordingDelegate, @unchecked Sendable {
    enum Event: Sendable {
        case ready, recording, failed(String), unavailable(String), captured(DraftMediaFile)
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

    func start() {
        queue.async { [self] in
            guard let camera = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) else {
                stream.continuation.yield(.unavailable("Fotocamera non disponibile. Puoi scegliere dalla libreria."))
                return
            }
            session.beginConfiguration()
            session.addInput(input)
            if session.canSetSessionPreset(.high) { session.sessionPreset = .high }
            if session.canAddOutput(photos) { session.addOutput(photos) }
            if session.canAddOutput(movies) { session.addOutput(movies) }
            session.commitConfiguration()
            rotation = AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: nil)
            session.startRunning()
            active = session.isRunning
            stream.continuation.yield(active ? .ready : .unavailable("Impossibile avviare la fotocamera."))
        }
    }

    func capture(video: Bool) {
        queue.async { [self] in
            let output: AVCaptureOutput = video ? movies : photos
            guard active, session.isRunning, let connection = output.connection(with: .video) else {
                stream.continuation.yield(.failed("Acquisizione non disponibile. Prova con la libreria."))
                return
            }
            if let angle = rotation?.videoRotationAngleForHorizonLevelCapture, connection.isVideoRotationAngleSupported(angle) {
                connection.videoRotationAngle = angle
            }
            if video {
                guard let device = AVCaptureDevice.default(for: .audio),
                      let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else {
                    stream.continuation.yield(.failed("Microfono non disponibile."))
                    return
                }
                session.beginConfiguration()
                session.addInput(input)
                microphone = input
                session.commitConfiguration()
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).mov")
                movies.startRecording(to: url, recordingDelegate: self)
            } else {
                guard photos.availablePhotoCodecTypes.contains(.jpeg) else {
                    stream.continuation.yield(.failed("La fotocamera non supporta foto JPEG."))
                    return
                }
                let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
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
        guard let data else {
            stream.continuation.yield(.failed("Scatto non riuscito. Riprova."))
            return
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).jpg")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            try data.write(to: url, options: .atomic)
            stream.continuation.yield(.captured(try DraftMediaFile(copying: url, mimeType: "image/jpeg")))
        } catch { stream.continuation.yield(.failed(error.localizedDescription)) }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        stream.continuation.yield(.recording)
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo url: URL, from connections: [AVCaptureConnection], error: Error?) {
        let successful = error == nil || (error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool == true
        queue.async { [self] in
            defer { try? FileManager.default.removeItem(at: url) }
            if let microphone {
                session.removeInput(microphone)
                self.microphone = nil
            }
            guard active, successful else {
                stream.continuation.yield(.failed("Registrazione interrotta. Riprova."))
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
        override func layoutSubviews() {
            super.layoutSubviews()
            guard let device = (preview.session?.inputs.first as? AVCaptureDeviceInput)?.device,
                  let connection = preview.connection else { return }
            let angle = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: preview).videoRotationAngleForHorizonLevelPreview
            if connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
        }
    }
    let session: AVCaptureSession
    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.preview.session = session
        view.preview.videoGravity = .resizeAspect
        return view
    }
    func updateUIView(_ uiView: Surface, context: Context) { uiView.setNeedsLayout() }
}
#else
private struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspect
        view.layer = preview
        view.wantsLayer = true
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
#endif

struct PostCamera: View {
    @Binding var busy: Bool
    let onLibrary: () -> Void
    let onCapture: (DraftMediaFile) -> Void
    @State private var driver = CameraDriver()
    @State private var ready = false
    @State private var recording = false
    @State private var video = false
    @State private var message: String?
    @Environment(\.scenePhase) private var phase

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                Color.black
                if ready { CameraPreview(session: driver.session) }
                if let message {
                    Text(message).multilineTextAlignment(.center).foregroundStyle(.white)
                        .padding().background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 12))
                        .padding()
                } else if !ready || (busy && !recording) { ProgressView().tint(.white) }
            }
            Picker("Modalità", selection: $video) {
                Text("Foto").tag(false)
                Text("Video").tag(true)
            }
            .pickerStyle(.segmented).frame(maxWidth: 240)
            .disabled(recording || busy || !ready)

            HStack(spacing: 24) {
                Button(action: onLibrary) {
                    Image(systemName: "photo.on.rectangle").font(.title2)
                }
                .buttonStyle(FeedCircleButtonStyle.profile)
                .accessibilityLabel("Scegli dalla libreria")
                .accessibilityIdentifier("compose-library")
                .disabled(recording || busy)

                Button(action: shutter) {
                    ZStack {
                        Circle().strokeBorder(.primary, lineWidth: 3)
                        if recording {
                            RoundedRectangle(cornerRadius: 6).fill(.red).frame(width: 30, height: 30)
                        } else { Circle().fill(video ? Color.red : Color.primary).padding(7) }
                    }.frame(width: 76, height: 76)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(recording ? "Termina registrazione" : video ? "Registra video" : "Scatta foto")
                .disabled(!ready || (busy && !recording))
                .opacity(ready ? 1 : 0.3)

                Group {
                    if recording { Image(systemName: "record.circle").foregroundStyle(.red) }
                    else { Color.clear }
                }.frame(width: 52, height: 52).accessibilityHidden(true)
            }.padding(.bottom, 20)
        }
        .task {
            guard AVCaptureDevice.default(for: .video) != nil else {
                message = "Fotocamera non disponibile. Scegli una foto o un video dalla libreria."
                return
            }
            guard await AVCaptureDevice.requestAccess(for: .video) else {
                message = "Accesso alla fotocamera negato. Puoi abilitarlo nelle impostazioni o utilizzare la libreria."
                return
            }
            guard !Task.isCancelled else { return }
            driver.start()
            for await event in driver.events {
                guard !Task.isCancelled else { break }
                busy = false
                switch event {
                case .ready: ready = true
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

    private func shutter() {
        message = nil
        busy = true
        if recording { recording = false; driver.endRecording(); return }
        if !video { driver.capture(video: false); return }
        Task {
            guard await AVCaptureDevice.requestAccess(for: .audio) else {
                busy = false
                message = "Per registrare video consenti l’accesso al microfono nelle impostazioni."
                return
            }
            guard phase != .background else { busy = false; return }
            driver.capture(video: true)
        }
    }
}
