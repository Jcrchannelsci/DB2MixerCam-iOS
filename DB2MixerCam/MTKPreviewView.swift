import SwiftUI
import MetalKit
import CoreImage

/// Affiche l'image traitée (anti-UV + cadrage + PIP) dans une vue Metal (MTKView).
final class PreviewCoordinator: NSObject, MTKViewDelegate {
    let ciContext: CIContext
    let device: MTLDevice?
    private var commandQueue: MTLCommandQueue?
    weak var view: MTKView?
    private let colorSpace = CGColorSpaceCreateDeviceRGB()
    private var image: CIImage?

    init(device: MTLDevice?, ciContext: CIContext) {
        self.device = device
        self.ciContext = ciContext
        super.init()
        if let d = device {
            commandQueue = d.makeCommandQueue()
        }
    }

    /// Appelé sur le thread principal à chaque image traitée.
    func show(_ img: CIImage) {
        image = img
        view?.draw()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable, let cb = commandQueue?.makeCommandBuffer() else { return }
        let dRect = CGRect(origin: .zero, size: view.drawableSize)
        var out = CIImage(color: CIColor(red: 0.03, green: 0.06, blue: 0.11, alpha: 1.0)).cropped(to: dRect)
        if let img = image {
            let ext = img.extent
            if ext.width > 1, ext.height > 1 {
                let scale = min(dRect.width / ext.width, dRect.height / ext.height)
                let w = ext.width * scale
                let h = ext.height * scale
                let fitX = (dRect.width - w) / 2.0
                let fitY = (dRect.height - h) / 2.0
                let normalized = img.transformed(by: CGAffineTransform(translationX: -ext.origin.x, y: -ext.origin.y))
                let scaled = normalized.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                let placed = scaled.transformed(by: CGAffineTransform(translationX: fitX, y: fitY))
                out = placed.composited(over: out)
            }
        }
        ciContext.render(out, to: drawable.texture, commandBuffer: cb, bounds: dRect, colorSpace: colorSpace)
        cb.present(drawable)
        cb.commit()
    }
}

struct CameraPreviewView: UIViewRepresentable {
    let coordinator: PreviewCoordinator

    func makeUIView(context: Context) -> MTKView {
        let v = MTKView(frame: .zero, device: coordinator.device)
        v.delegate = coordinator
        v.isPaused = true
        v.enableSetNeedsDisplay = false
        v.framebufferOnly = false
        v.colorPixelFormat = .bgra8Unorm
        v.autoResizeDrawable = true
        v.clearColor = MTLClearColor(red: 0.03, green: 0.06, blue: 0.11, alpha: 1.0)
        coordinator.view = v
        return v
    }

    func updateUIView(_ uiView: MTKView, context: Context) {}
}
