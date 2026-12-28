import CoreImage
import UIKit

/// DB2MixerCam 1.1.0 (iOS) — filtres d'image (anti-taches violettes UV, cadrage, incrustation PIP).
enum ImageFilters {

    // MARK: Anti-taches violettes (UV) — même formule que la version Android (StudioFilter.java)
    // Neutralise les reflets pourpres très lumineux (projecteurs, néons, LED) sans toucher au reste.
    private static let antiUVKernel: CIColorKernel? = {
        let source = """
        kernel vec4 antiUV(__sample s) {
            vec3 c = clamp(s.rgb, 0.0, 1.0);
            float m = max(c.r, max(c.g, c.b));
            float d = min(c.r, c.b) - c.g;
            if (m > 0.68 && d > 0.05) {
                float k = clamp((d - 0.05) * 5.0, 0.0, 1.0) * clamp((m - 0.68) * 3.5, 0.0, 1.0);
                c = mix(c, vec3(m), k * 0.88);
            }
            return vec4(clamp(c, 0.0, 1.0), s.a);
        }
        """
        return CIColorKernel(source: source)
    }()

    static func antiUV(_ image: CIImage) -> CIImage {
        if let kernel = antiUVKernel, let out = kernel.apply(extent: image.extent, arguments: [image]) {
            return out
        }
        return image
    }

    // MARK: Rotation / miroir
    /// rotationIndex : quart de tour horaire (0 = 0°, 1 = 90°, 2 = 180°, 3 = 270°).
    /// mirrorH : effet glace gauche/droite. mirrorV : retourner haut/bas.
    static func transform(_ image: CIImage, rotationIndex: Int, mirrorH: Bool, mirrorV: Bool) -> CIImage {
        var img = image
        switch ((rotationIndex % 4) + 4) % 4 {
        case 1: img = img.oriented(.right)      // 90° horaire
        case 2: img = img.oriented(.down)       // 180°
        case 3: img = img.oriented(.left)       // 270° horaire
        default: break
        }
        if mirrorH { img = img.oriented(.upMirrored) }
        if mirrorV { img = img.oriented(.downMirrored) }
        let e = img.extent
        if e.origin != .zero {
            img = img.transformed(by: CGAffineTransform(translationX: -e.origin.x, y: -e.origin.y))
        }
        return img
    }

    // MARK: Incrustation PIP
    /// Rectangle de l'incrustation dans l'image (coordonnées Core Image : origine en bas à gauche).
    /// pos : 0 = haut-droite, 1 = haut-gauche, 2 = bas-gauche, 3 = bas-droite.
    static func pipRect(in extent: CGRect, pos: Int, sizePercent: CGFloat, mediaAspect: CGFloat) -> CGRect {
        let aspect = max(mediaAspect, 0.05)
        var pipW = extent.width * max(sizePercent, 5) / 100.0
        var pipH = pipW / aspect
        let maxH = extent.height * 0.9
        if pipH > maxH {
            pipH = maxH
            pipW = pipH * aspect
        }
        let margin = extent.width * 0.03
        let x: CGFloat
        let y: CGFloat
        switch pos {
        case 1:
            x = extent.minX + margin
            y = extent.maxY - margin - pipH
        case 2:
            x = extent.minX + margin
            y = extent.minY + margin
        case 3:
            x = extent.maxX - margin - pipW
            y = extent.minY + margin
        default:
            x = extent.maxX - margin - pipW
            y = extent.maxY - margin - pipH
        }
        return CGRect(x: x, y: y, width: pipW, height: pipH)
    }

    static func compositePip(base: CIImage, overlay: CIImage, pos: Int, sizePercent: CGFloat) -> CIImage {
        let ext = base.extent
        let oext = overlay.extent
        guard oext.width > 0, oext.height > 0 else { return base }
        let target = pipRect(in: ext, pos: pos, sizePercent: sizePercent, mediaAspect: oext.width / oext.height)
        let scale = min(target.width / oext.width, target.height / oext.height)
        let dw = oext.width * scale
        let dh = oext.height * scale
        let dx = target.minX + (target.width - dw) / 2.0
        let dy = target.minY + (target.height - dh) / 2.0
        let normalized = overlay.transformed(by: CGAffineTransform(translationX: -oext.origin.x, y: -oext.origin.y))
        let scaled = normalized.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let placed = scaled.transformed(by: CGAffineTransform(translationX: dx, y: dy))
        return placed.composited(over: base)
    }
}
