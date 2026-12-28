import AVFoundation
import CoreImage
import QuartzCore

/// Lecture d'une vidéo en boucle et sans son pour l'incrustation PIP (PIP vidéo muette, comme sur Android).
final class PipVideoPlayer {
    private let player = AVPlayer()
    private let output: AVPlayerItemVideoOutput
    private var cached: CIImage?
    private var endObserver: NSObjectProtocol?
    private(set) var isReady = false
    private(set) var currentURL: URL?

    init() {
        output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
        ])
        player.isMuted = true
        player.actionAtItemEnd = .none
        player.automaticallyWaitsToMinimizeStalling = false
    }

    deinit {
        stop()
    }

    func start(url: URL) {
        stop()
        currentURL = url
        let asset = AVURLAsset(url: url)
        let item = AVPlayerItem(asset: asset)
        item.add(output)
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in
            self?.player.seek(to: .zero)
            self?.player.play()
        }
        player.replaceCurrentItem(with: item)
        player.play()
        isReady = true
    }

    func stop() {
        isReady = false
        currentURL = nil
        if let o = endObserver {
            NotificationCenter.default.removeObserver(o)
            endObserver = nil
        }
        player.pause()
        player.replaceCurrentItem(with: nil)
        cached = nil
    }

    /// À appeler depuis la file de traitement vidéo : renvoie la dernière image de la vidéo PIP.
    func image() -> CIImage? {
        guard isReady, player.currentItem != nil else { return cached }
        let t = output.itemTime(forHostTime: CACurrentMediaTime())
        if output.hasNewPixelBuffer(forItemTime: t),
           let pb = output.copyPixelBuffer(forItemTime: t, itemTimeForDisplay: nil) {
            cached = CIImage(cvPixelBuffer: pb)
        }
        return cached
    }
}
