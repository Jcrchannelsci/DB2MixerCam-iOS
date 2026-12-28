import AVFoundation
import CoreImage
import UIKit
import Photos
import Metal
import QuartzCore

/// Moteur de DB2MixerCam 1.1.0 (iOS) : caméra, anti-UV, orientation/miroir, PIP image ou vidéo,
/// photo, enregistrement vidéo (MP4 avec son) et télécommande web locale (port 8088).
final class CameraController: NSObject, ObservableObject {

    // MARK: - Constantes
    static let appVersion = "1.1.0"
    static let remotePort: UInt16 = 8088
    static let pipPosNames = ["Haut-droite", "Haut-gauche", "Bas-gauche", "Bas-droite"]
    static let pipPosTags = ["haut-droite", "haut-gauche", "bas-gauche", "bas-droite"]
    static let pipSizes = [20, 30, 40, 50]

    // MARK: - Réglages publiés (persistés dans UserDefaults)
    @Published var mirrorEffect: Bool = UserDefaults.standard.bool(forKey: "mirror") {
        didSet { UserDefaults.standard.set(mirrorEffect, forKey: "mirror"); syncSettings() }
    }
    @Published var flipV: Bool = UserDefaults.standard.bool(forKey: "flipV") {
        didSet { UserDefaults.standard.set(flipV, forKey: "flipV"); syncSettings() }
    }
    @Published var orientMode: Int = UserDefaults.standard.integer(forKey: "orientMode") {
        didSet { UserDefaults.standard.set(orientMode, forKey: "orientMode"); syncSettings() }
    }
    @Published var pipOn: Bool = UserDefaults.standard.bool(forKey: "pipOn") {
        didSet { UserDefaults.standard.set(pipOn, forKey: "pipOn"); syncSettings() }
    }
    @Published var pipType: String = UserDefaults.standard.string(forKey: "pipType") ?? "image" {
        didSet { UserDefaults.standard.set(pipType, forKey: "pipType"); syncSettings() }
    }
    @Published var pipPos: Int = UserDefaults.standard.integer(forKey: "pipPos") {
        didSet { UserDefaults.standard.set(pipPos, forKey: "pipPos"); syncSettings() }
    }
    @Published var pipSize: Int = {
        let v = UserDefaults.standard.integer(forKey: "pipSize")
        return v == 0 ? 30 : v
    }() {
        didSet { UserDefaults.standard.set(pipSize, forKey: "pipSize"); syncSettings() }
    }

    // MARK: - État affiché
    @Published var status: String = "Démarrage…"
    @Published var isRecording: Bool = false
    @Published var isFront: Bool = false
    @Published var torchOn: Bool = false
    @Published var zoomFactor: CGFloat = 1
    @Published var zoomMax: CGFloat = 1
    @Published var batteryText: String = "BAT —"
    @Published var pipImageAvailable: Bool = false
    @Published var pipVideoAvailable: Bool = false
    @Published var remoteRunning: Bool = false

    // MARK: - Capture
    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "db2mixercam.session")
    private let videoQueue = DispatchQueue(label: "db2mixercam.video")
    let device: MTLDevice?
    let ciContext: CIContext
    let preview: PreviewCoordinator

    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    private let videoOutput = AVCaptureVideoDataOutput()
    private let audioOutput = AVCaptureAudioDataOutput()
    private var videoConnection: AVCaptureConnection?
    private var currentDevice: AVCaptureDevice?
    private var configured = false
    private var lastIO: UIInterfaceOrientation = .unknown
    private var orientationTimer: Timer?

    // MARK: - Réglages lus par la file vidéo (protégés par cfgLock)
    private struct Settings {
        var mirror = false
        var flipV = false
        var orientMode = 0
        var pipOn = false
        var pipType = "image"
        var pipPos = 0
        var pipSize = 30
    }
    private let cfgLock = NSLock()
    private var cfg = Settings()

    // MARK: - Dernière image traitée (pour la photo)
    private let latestLock = NSLock()
    private var latestImage: CIImage?

    // MARK: - PIP (protégé par pipLock)
    private let pipLock = NSLock()
    private var pipImage: CIImage?
    private var pipVideo: PipVideoPlayer?
    private var pipVideoURL: URL?
    private var pipImageURL: URL?

    // MARK: - Enregistrement vidéo (objets touchés uniquement sur videoQueue)
    private var recordingWanted = false
    private var assetWriter: AVAssetWriter?
    private var videoWriterInput: AVAssetWriterInput?
    private var audioWriterInput: AVAssetWriterInput?
    private var pixelBufferAdaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var recordURL: URL?

    // MARK: - Télécommande
    private var http: HTTPServer?
    let remoteToken: String = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8)).lowercased()

    // MARK: - Init
    override init() {
        let dev = MTLCreateSystemDefaultDevice()
        let ctx = dev.map { CIContext(mtlDevice: $0) } ?? CIContext()
        device = dev
        ciContext = ctx
        preview = PreviewCoordinator(device: dev, ciContext: ctx)
        super.init()
        loadPipFromDisk()
        syncSettings()
        setupBatteryMonitoring()
        NotificationCenter.default.addObserver(self, selector: #selector(audioSessionInterrupted), name: AVAudioSession.interruptionNotification, object: nil)
    }

    deinit {
        orientationTimer?.invalidate()
        NotificationCenter.default.removeObserver(self)
        http?.stop()
        if session.isRunning { session.stopRunning() }
    }

    // MARK: - Réglages
    private func syncSettings() {
        cfgLock.lock()
        cfg = Settings(mirror: mirrorEffect, flipV: flipV, orientMode: orientMode, pipOn: pipOn, pipType: pipType, pipPos: pipPos, pipSize: pipSize)
        cfgLock.unlock()
    }

    func setStatus(_ s: String) {
        DispatchQueue.main.async { self.status = s }
    }

    func orientationLabel() -> String {
        let modes = ["Auto", "Retour 180°", "+90°", "+270°"]
        let m = modes[max(0, min(3, orientMode))]
        return "\(m) · miroir G/D \(mirrorEffect ? "ON" : "OFF") · miroir H/B \(flipV ? "ON" : "OFF")"
    }

    func pipStatus() -> String {
        if !pipOn { return "inactif" }
        let tag = CameraController.pipPosTags[max(0, min(3, pipPos))]
        if pipType == "video" {
            return pipVideoURL != nil ? "vidéo muette (\(tag), \(pipSize) %)" : "vidéo non choisie"
        }
        return pipImage != nil ? "image (\(tag), \(pipSize) %)" : "image non choisie"
    }

    func summary() -> String {
        return "DB2MixerCam \(CameraController.appVersion) (iOS) · 720p / 30 i/s · Caméra \(isFront ? "avant" : "arrière") · Cadrage : \(orientationLabel()) · PIP : \(pipStatus()) · Enregistrement : \(isRecording ? "en cours" : "arrêté")"
    }

    // MARK: - Démarrage caméra
    func start() {
        let proceed = {
            DispatchQueue.main.async { self.setupSession() }
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            AVCaptureDevice.requestAccess(for: .audio) { _ in proceed() }
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                if granted {
                    AVCaptureDevice.requestAccess(for: .audio) { _ in proceed() }
                } else {
                    DispatchQueue.main.async { self.status = "Caméra et micro nécessaires. Autorisez-les dans Réglages → DB2MixerCam." }
                }
            }
        default:
            status = "Caméra refusée. Autorisez-la dans Réglages → DB2MixerCam → Caméra."
        }
    }

    private func setupSession() {
        sessionQueue.async {
            if self.configured {
                if !self.session.isRunning { self.session.startRunning() }
                return
            }
            self.session.beginConfiguration()
            self.session.sessionPreset = .hd1280x720

            if let dev = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) ?? AVCaptureDevice.default(for: .video),
               let input = try? AVCaptureDeviceInput(device: dev), self.session.canAddInput(input) {
                self.session.addInput(input)
                self.videoInput = input
                self.currentDevice = dev
            }
            if let mic = AVCaptureDevice.default(for: .audio),
               let ai = try? AVCaptureDeviceInput(device: mic), self.session.canAddInput(ai) {
                self.session.addInput(ai)
                self.audioInput = ai
            }

            self.videoOutput.alwaysDiscardsLateVideoFrames = true
            self.videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)]
            self.videoOutput.setSampleBufferDelegate(self, queue: self.videoQueue)
            if self.session.canAddOutput(self.videoOutput) { self.session.addOutput(self.videoOutput) }
            self.videoConnection = self.videoOutput.connection(with: .video)

            self.audioOutput.audioSettings = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: 44100,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false
            ]
            self.audioOutput.setSampleBufferDelegate(self, queue: self.videoQueue)
            if self.session.canAddOutput(self.audioOutput) { self.session.addOutput(self.audioOutput) }

            self.session.commitConfiguration()

            // Audio : enregistrement + lecture (PIP muette). Configuration AVANT startRunning.
            let audioSession = AVAudioSession.sharedInstance()
            try? audioSession.setCategory(.playAndRecord, mode: .videoRecording, options: [.defaultToSpeaker])
            try? audioSession.setActive(true)

            self.videoConnection = self.videoOutput.connection(with: .video)
            let io0 = self.interfaceOrientation()
            if let conn = self.videoConnection {
                if conn.isVideoMirroringSupported { conn.isVideoMirrored = false }
                if conn.isVideoOrientationSupported, let v = AVCaptureVideoOrientation(rawValue: io0.rawValue) {
                    conn.videoOrientation = v
                }
            }
            self.lastIO = io0
            self.configureDevice(self.currentDevice)
            self.session.startRunning()
            self.configured = true

            DispatchQueue.main.async {
                self.updateDeviceState()
                self.status = "Prêt · 720p / 30 i/s · Caméra arrière · cadrage \(self.orientationLabel())"
                self.startOrientationTimer()
                self.startRemoteServer()
            }
        }
    }

    // MARK: - Orientation
    private func interfaceOrientation() -> UIInterfaceOrientation {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let active = scenes.first(where: { $0.activationState == .foregroundActive }) {
            return active.interfaceOrientation
        }
        return scenes.first?.interfaceOrientation ?? .landscapeRight
    }

    private func applyOrientation(_ io: UIInterfaceOrientation) {
        guard let conn = videoConnection else { return }
        if conn.isVideoOrientationSupported, let v = AVCaptureVideoOrientation(rawValue: io.rawValue) {
            conn.videoOrientation = v
        }
    }

    private func startOrientationTimer() {
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        orientationTimer?.invalidate()
        orientationTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            let io = self.interfaceOrientation()
            if io != self.lastIO && io != .unknown {
                self.lastIO = io
                self.sessionQueue.async { self.applyOrientation(io) }
                self.status = "Écran tourné · cadrage \(self.orientationLabel())"
            }
        }
    }

    private func configureDevice(_ dev: AVCaptureDevice?) {
        guard let dev = dev else { return }
        do {
            try dev.lockForConfiguration()
            if dev.isFocusModeSupported(.continuousAutoFocus) { dev.focusMode = .continuousAutoFocus }
            if dev.isExposureModeSupported(.continuousAutoExposure) { dev.exposureMode = .continuousAutoExposure }
            if dev.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) { dev.whiteBalanceMode = .continuousAutoWhiteBalance }
            dev.videoZoomFactor = 1.0
            dev.unlockForConfiguration()
        } catch {
        }
    }

    private func updateDeviceState() {
        if let d = currentDevice {
            zoomMax = max(1.0, min(d.maxAvailableVideoZoomFactor, 5.0))
            zoomFactor = max(1.0, d.videoZoomFactor)
        } else {
            zoomMax = 1
            zoomFactor = 1
        }
    }

    // MARK: - Zoom / torche / caméra
    func setZoom(_ factor: CGFloat) {
        let clamped = max(1.0, min(max(zoomMax, 1.0), factor))
        zoomFactor = clamped
        sessionQueue.async {
            guard let dev = self.currentDevice else { return }
            let z = max(1.0, min(min(dev.maxAvailableVideoZoomFactor, 5.0), clamped))
            do {
                try dev.lockForConfiguration()
                dev.videoZoomFactor = z
                dev.unlockForConfiguration()
                DispatchQueue.main.async { self.zoomFactor = z }
            } catch {
            }
        }
    }

    func toggleTorch() {
        setTorch(!torchOn)
    }

    func setTorch(_ on: Bool) {
        sessionQueue.async {
            guard let dev = self.currentDevice, dev.hasTorch else {
                DispatchQueue.main.async { self.status = "Torche indisponible sur cette caméra." }
                return
            }
            do {
                try dev.lockForConfiguration()
                if on && dev.isTorchModeSupported(.on) {
                    try dev.setTorchModeOn(level: 1.0)
                } else if dev.isTorchModeSupported(.off) {
                    dev.torchMode = .off
                }
                dev.unlockForConfiguration()
                let active = dev.torchMode == .on
                DispatchQueue.main.async { self.torchOn = active }
            } catch {
                DispatchQueue.main.async { self.torchOn = false }
            }
        }
    }

    func switchCamera() {
        sessionQueue.async {
            guard let cur = self.videoInput else { return }
            let newPos: AVCaptureDevice.Position = cur.device.position == .back ? .front : .back
            guard let dev = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: newPos) ?? AVCaptureDevice.default(for: .video),
                  let newInput = try? AVCaptureDeviceInput(device: dev) else { return }
            self.session.beginConfiguration()
            self.session.removeInput(cur)
            if self.session.canAddInput(newInput) {
                self.session.addInput(newInput)
                self.videoInput = newInput
                self.currentDevice = dev
            } else {
                self.session.addInput(cur)
            }
            self.session.commitConfiguration()
            self.videoConnection = self.videoOutput.connection(with: .video)
            if let conn = self.videoConnection, conn.isVideoMirroringSupported { conn.isVideoMirrored = false }
            self.applyOrientation(self.interfaceOrientation())
            self.configureDevice(self.currentDevice)
            let front = newPos == .front
            DispatchQueue.main.async {
                self.isFront = front
                self.torchOn = false
                self.updateDeviceState()
                self.status = "Caméra \(front ? "avant" : "arrière") · cadrage \(self.orientationLabel())"
            }
        }
    }

    // MARK: - Images PIP (image fixe ou vidéo muette)
    private var documentsDir: URL {
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private func loadPipFromDisk() {
        let img = documentsDir.appendingPathComponent("pip-image.png")
        if let d = try? Data(contentsOf: img), let ui = UIImage(data: d) {
            pipImage = CIImage(image: ui)
            pipImageURL = img
            pipImageAvailable = true
        }
        if let files = try? FileManager.default.contentsOfDirectory(at: documentsDir, includingPropertiesForKeys: nil) {
            let videos = files.filter { $0.lastPathComponent.hasPrefix("pip-video-") }.sorted { $0.lastPathComponent > $1.lastPathComponent }
            if let v = videos.first {
                pipVideoURL = v
                pipVideoAvailable = true
            }
        }
    }

    func setPipImage(_ image: UIImage) {
        let maxSide: CGFloat = 1280
        var ui = image
        let m = max(image.size.width, image.size.height)
        if m > maxSide {
            let k = maxSide / m
            let newSize = CGSize(width: image.size.width * k, height: image.size.height * k)
            UIGraphicsBeginImageContextWithOptions(newSize, true, 1.0)
            image.draw(in: CGRect(origin: .zero, size: newSize))
            ui = UIGraphicsGetImageFromCurrentImageContext() ?? image
            UIGraphicsEndImageContext()
        }
        guard let ci = CIImage(image: ui) else { return }
        pipLock.lock()
        pipImage = ci
        let url = documentsDir.appendingPathComponent("pip-image.png")
        try? ui.pngData()?.write(to: url)
        pipImageURL = url
        pipLock.unlock()
        pipImageAvailable = true
        pipType = "image"
        pipOn = true
        status = "PIP image enregistrée et activée."
    }

    func setPipVideo(url: URL) {
        let dest = documentsDir.appendingPathComponent("pip-video-\(Int(Date().timeIntervalSince1970)).mp4")
        try? FileManager.default.removeItem(at: dest)
        do {
            try FileManager.default.copyItem(at: url, to: dest)
        } catch {
            status = "PIP vidéo : copie impossible (\(error.localizedDescription))."
            return
        }
        pipLock.lock()
        pipVideo?.stop()
        pipVideo = nil
        pipVideoURL = dest
        pipLock.unlock()
        pipVideoAvailable = true
        pipType = "video"
        pipOn = true
        status = "PIP vidéo choisi et activé (muet, en boucle)."
    }

    func togglePipRemote(_ force: Bool? = nil) {
        let on = force ?? !pipOn
        if on && pipImage == nil && pipVideoURL == nil {
            status = "PIP : choisir d'abord une image ou une vidéo dans le panneau PIP."
            return
        }
        pipOn = on
        status = on ? "PIP activé · \(pipStatus())" : "PIP désactivé."
    }

    private func cyclePipSize() {
        let sizes = CameraController.pipSizes
        if let i = sizes.firstIndex(of: pipSize) {
            pipSize = sizes[(i + 1) % sizes.count]
        } else {
            pipSize = sizes[0]
        }
    }

    // MARK: - Photo
    func takePhoto() {
        latestLock.lock()
        let img = latestImage
        latestLock.unlock()
        guard let image = img else {
            status = "Preview nécessaire."
            return
        }
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let cg = ciContext.createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: cs) else {
            status = "Photo : rendu impossible."
            return
        }
        let ui = UIImage(cgImage: cg)
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { st in
            guard st == .authorized || st == .limited else {
                DispatchQueue.main.async { self.status = "Autorisez l'accès Photos (ajout) dans Réglages." }
                return
            }
            PHPhotoLibrary.shared().performChanges({
                _ = PHAssetChangeRequest.creationRequestForAsset(from: ui)
            }) { ok, err in
                DispatchQueue.main.async {
                    self.status = ok ? "Photo enregistrée dans la galerie." : "Photo : \(err?.localizedDescription ?? "échec")"
                }
            }
        }
    }

    // MARK: - Enregistrement vidéo local (MP4 H.264 + AAC, avec filtre, cadrage et PIP)
    func toggleRecord() {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        guard !isRecording else { return }
        isRecording = true
        recordingWanted = true
        videoQueue.async {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("DB2MixerCam-\(Int(Date().timeIntervalSince1970)).mp4")
            try? FileManager.default.removeItem(at: url)
            self.recordURL = url
        }
        status = "Enregistrement local actif."
    }

    private func stopRecording() {
        guard isRecording else { return }
        isRecording = false
        recordingWanted = false
        videoQueue.async {
            guard let writer = self.assetWriter else {
                DispatchQueue.main.async { self.status = "Enregistrement arrêté." }
                return
            }
            self.videoWriterInput?.markAsFinished()
            self.audioWriterInput?.markAsFinished()
            let url = self.recordURL
            writer.finishWriting {
                let ok = writer.status == .completed
                self.assetWriter = nil
                self.videoWriterInput = nil
                self.audioWriterInput = nil
                self.pixelBufferAdaptor = nil
                self.recordURL = nil
                if ok, let u = url {
                    self.saveVideoToPhotos(u)
                } else {
                    DispatchQueue.main.async { self.status = "Vidéo : échec de l'enregistrement." }
                }
            }
        }
    }

    private func beginWriter(with image: CIImage, at pts: CMTime) {
        guard let url = recordURL else { return }
        let ext = image.extent
        let w = Int(ext.width) & ~1
        let h = Int(ext.height) & ~1
        guard w > 1, h > 1 else { return }
        do {
            let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
            let vSettings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: w,
                AVVideoHeightKey: h,
                AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 6_000_000]
            ]
            let vInput = AVAssetWriterInput(mediaType: .video, outputSettings: vSettings)
            vInput.expectsMediaDataInRealTime = true
            let attrs: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
                kCVPixelBufferWidthKey as String: w,
                kCVPixelBufferHeightKey as String: h
            ]
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vInput, sourcePixelBufferAttributes: attrs)
            let aSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 44100,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 128000
            ]
            let aInput = AVAssetWriterInput(mediaType: .audio, outputSettings: aSettings)
            aInput.expectsMediaDataInRealTime = true
            if writer.canAdd(vInput) { writer.add(vInput) }
            if writer.canAdd(aInput) { writer.add(aInput) }
            if writer.startWriting() {
                writer.startSession(atSourceTime: pts)
                assetWriter = writer
                videoWriterInput = vInput
                audioWriterInput = aInput
                pixelBufferAdaptor = adaptor
            }
        } catch {
            let msg = error.localizedDescription
            DispatchQueue.main.async {
                self.status = "Vidéo : \(msg)"
                self.isRecording = false
            }
            recordURL = nil
        }
    }

    private func appendVideo(_ image: CIImage, pts: CMTime) {
        guard recordingWanted else { return }
        if assetWriter == nil { beginWriter(with: image, at: pts) }
        guard let writer = assetWriter, writer.status == .writing,
              let input = videoWriterInput, input.isReadyForMoreMediaData,
              let adaptor = pixelBufferAdaptor, let pool = adaptor.pixelBufferPool else { return }
        var pbOut: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pbOut)
        guard let pb = pbOut else { return }
        let bounds = CGRect(x: 0, y: 0, width: CVPixelBufferGetWidth(pb), height: CVPixelBufferGetHeight(pb))
        ciContext.render(image, to: pb, bounds: bounds, colorSpace: CGColorSpaceCreateDeviceRGB())
        adaptor.append(pb, withPresentationTime: pts)
    }

    private func handleAudio(_ sb: CMSampleBuffer) {
        guard recordingWanted, let writer = assetWriter, writer.status == .writing,
              let aInput = audioWriterInput, aInput.isReadyForMoreMediaData else { return }
        aInput.append(sb)
    }

    private func saveVideoToPhotos(_ url: URL) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { st in
            guard st == .authorized || st == .limited else {
                DispatchQueue.main.async { self.status = "Autorisez l'accès Photos pour enregistrer la vidéo." }
                return
            }
            PHPhotoLibrary.shared().performChanges({
                _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
            }) { ok, err in
                DispatchQueue.main.async {
                    self.status = ok ? "Vidéo enregistrée dans la galerie." : "Vidéo : \(err?.localizedDescription ?? "échec")"
                }
            }
        }
    }

    // MARK: - Batterie
    private func setupBatteryMonitoring() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        NotificationCenter.default.addObserver(self, selector: #selector(batteryChanged), name: UIDevice.batteryLevelDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(batteryChanged), name: UIDevice.batteryStateDidChangeNotification, object: nil)
        batteryChanged()
    }

    @objc private func batteryChanged() {
        let level = UIDevice.current.batteryLevel
        let pct = level < 0 ? "—" : "\(Int(level * 100))%"
        let state = UIDevice.current.batteryState
        let charge = (state == .charging || state == .full) ? " ⚡" : ""
        let txt = "BAT \(pct)\(charge)"
        DispatchQueue.main.async { self.batteryText = txt }
    }

    @objc private func audioSessionInterrupted(_ note: Notification) {
        setStatus("Audio interrompu par le système.")
    }

    // MARK: - Télécommande web (port 8088)
    private func startRemoteServer() {
        guard http == nil else { return }
        let server = HTTPServer(port: CameraController.remotePort)
        server.handler = { [weak self] req in
            guard let self = self else {
                return HTTPServer.Response(status: 404, contentType: "text/plain; charset=utf-8", body: Data())
            }
            return self.handleHTTP(req)
        }
        do {
            try server.start()
            http = server
            remoteRunning = true
        } catch {
            remoteRunning = false
        }
    }

    private func handleHTTP(_ req: HTTPServer.Request) -> HTTPServer.Response {
        var message = "Les commandes utilisent les réglages enregistrés sur l'iPhone."
        let providedCode = req.query["code"] ?? ""
        let auth = !providedCode.isEmpty && providedCode == remoteToken
        if req.method == "POST" && req.path == "/cmd" {
            if auth {
                let cmd = req.query["cmd"] ?? ""
                var result = ""
                let sem = DispatchSemaphore(value: 0)
                DispatchQueue.main.async {
                    result = self.executeRemote(cmd, confirm: req.query["confirm"] == "yes")
                    sem.signal()
                }
                _ = sem.wait(timeout: .now() + 2.0)
                message = result
            } else if !providedCode.isEmpty {
                message = "Code incorrect."
            } else {
                message = "Code requis."
            }
        }
        var summaryText = ""
        var batteryTxt = ""
        let sem2 = DispatchSemaphore(value: 0)
        DispatchQueue.main.async {
            summaryText = self.summary()
            batteryTxt = self.batteryText
            sem2.signal()
        }
        _ = sem2.wait(timeout: .now() + 1.0)
        let html = TabletPage.render(auth: auth, token: providedCode, summary: summaryText, battery: batteryTxt, message: message)
        return HTTPServer.Response(status: 200, contentType: "text/html; charset=utf-8", body: Data(html.utf8))
    }

    @discardableResult
    private func executeRemote(_ cmd: String, confirm: Bool) -> String {
        switch cmd {
        case "camera":
            switchCamera()
            return "Changement de caméra demandé."
        case "photo":
            takePhoto()
            return "Photo demandée."
        case "zoom1":
            setZoom(1.0)
            return "Zoom ×1."
        case "zoom2":
            setZoom(2.0)
            return "Zoom ×2."
        case "zoomin":
            setZoom(zoomFactor + 0.5)
            return "Zoom +."
        case "zoomout":
            setZoom(zoomFactor - 0.5)
            return "Zoom −."
        case "record":
            toggleRecord()
            return isRecording ? "Enregistrement démarré." : "Enregistrement arrêté."
        case "stop":
            if isRecording { stopRecording() }
            status = "Arrêté · Preview actif"
            return "Enregistrement arrêté."
        case "pip":
            togglePipRemote()
            return "PIP : \(pipStatus())."
        case "pipimg":
            if pipImage != nil {
                pipType = "image"
                pipOn = true
                status = "PIP activé · image"
                return "PIP activé avec l'image enregistrée."
            }
            return "PIP : aucune image enregistrée sur l'iPhone."
        case "pipvid":
            if pipVideoURL != nil {
                pipType = "video"
                pipOn = true
                status = "PIP activé · vidéo muette"
                return "PIP activé avec la vidéo enregistrée."
            }
            return "PIP : aucune vidéo enregistrée sur l'iPhone."
        case "pippos":
            pipPos = (pipPos + 1) % 4
            status = "PIP : coin \(CameraController.pipPosTags[max(0, min(3, pipPos))])"
            return "PIP : coin \(CameraController.pipPosNames[max(0, min(3, pipPos))])."
        case "pipsize":
            cyclePipSize()
            status = "PIP : taille \(pipSize) %"
            return "PIP : taille \(pipSize) %."
        case "mirror":
            mirrorEffect.toggle()
            status = "Cadrage : \(orientationLabel())"
            return "Miroir G/D \(mirrorEffect ? "activé" : "désactivé") · \(orientationLabel())"
        case "mirrorv":
            flipV.toggle()
            status = "Cadrage : \(orientationLabel())"
            return "Miroir H/B \(flipV ? "activé" : "désactivé") · \(orientationLabel())"
        case "rotate":
            orientMode = (orientMode + 1) % 4
            status = "Cadrage : \(orientationLabel())"
            return "Cadrage : \(orientationLabel())"
        case "orientauto":
            orientMode = 0
            mirrorEffect = false
            flipV = false
            status = "Cadrage : \(orientationLabel())"
            return "Cadrage normal rétabli : \(orientationLabel())"
        case "torch":
            setTorch(!torchOn)
            return "Torche \(torchOn ? "activée" : "désactivée")."
        case "live":
            return confirm ? "Le direct RTMP/SRT n'est pas inclus dans cette version iOS : utilisez Filmer pour enregistrer localement." : "Confirmation GO LIVE manquante."
        case "refresh":
            return "État actualisé."
        default:
            return "Commande inconnue."
        }
    }
}

// MARK: - Flux caméra (vidéo + audio)
extension CameraController: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output === audioOutput {
            handleAudio(sampleBuffer)
            return
        }
        guard output === videoOutput, let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)

        cfgLock.lock()
        let c = cfg
        cfgLock.unlock()

        // 1) Anti-taches violettes UV : toujours actif.
        var img = ImageFilters.antiUV(CIImage(cvPixelBuffer: pb))

        // 2) Orientation manuelle complémentaire + miroir (par défaut : aucun miroir, image normale non inversée).
        let extra: Int
        switch c.orientMode {
        case 1: extra = 2   // Retourner 180°
        case 2: extra = 1   // +90° horaire
        case 3: extra = 3   // +270° horaire
        default: extra = 0
        }
        img = ImageFilters.transform(img, rotationIndex: extra, mirrorH: c.mirror, mirrorV: c.flipV)

        // 3) Incrustation PIP (image fixe ou vidéo muette en boucle).
        if c.pipOn {
            if c.pipType == "video" {
                pipLock.lock()
                let url = pipVideoURL
                if pipVideo == nil, let u = url {
                    pipVideo = PipVideoPlayer()
                    pipVideo?.start(url: u)
                }
                let pv = pipVideo
                pipLock.unlock()
                if let ov = pv?.image() {
                    img = ImageFilters.compositePip(base: img, overlay: ov, pos: c.pipPos, sizePercent: CGFloat(c.pipSize))
                }
            } else {
                pipLock.lock()
                let ov = pipImage
                pipLock.unlock()
                if let ov = ov {
                    img = ImageFilters.compositePip(base: img, overlay: ov, pos: c.pipPos, sizePercent: CGFloat(c.pipSize))
                }
            }
        }

        // 4) Dernière image traitée (photo).
        latestLock.lock()
        latestImage = img
        latestLock.unlock()

        // 5) Aperçu.
        DispatchQueue.main.async { self.preview.show(img) }

        // 6) Enregistrement local.
        if recordingWanted {
            appendVideo(img, pts: pts)
        }
    }
}
