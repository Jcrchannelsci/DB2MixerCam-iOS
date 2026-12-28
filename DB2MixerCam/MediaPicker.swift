import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

/// Sélecteur de photo ou de vidéo (PHPicker : pas besoin d'autoriser toute la galerie).
struct MediaPicker: UIViewControllerRepresentable {
    enum Kind: String, Identifiable {
        case image, video
        var id: String { rawValue }
    }

    enum PickResult {
        case image(UIImage)
        case video(URL)
        case none
    }

    let kind: Kind
    let onPick: (PickResult) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration()
        config.filter = kind == .image ? .images : .videos
        config.selectionLimit = 1
        let vc = PHPickerViewController(configuration: config)
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let parent: MediaPicker

        init(_ parent: MediaPicker) {
            self.parent = parent
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            guard let provider = results.first?.itemProvider else {
                parent.onPick(.none)
                return
            }
            if parent.kind == .image {
                guard provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) else {
                    parent.onPick(.none)
                    return
                }
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    DispatchQueue.main.async {
                        if let d = data, let ui = UIImage(data: d) {
                            self.parent.onPick(.image(ui))
                        } else {
                            self.parent.onPick(.none)
                        }
                    }
                }
            } else {
                guard provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) else {
                    parent.onPick(.none)
                    return
                }
                provider.loadFileRepresentation(forTypeIdentifier: UTType.movie.identifier) { url, _ in
                    guard let src = url else {
                        DispatchQueue.main.async { self.parent.onPick(.none) }
                        return
                    }
                    let ext = src.pathExtension.isEmpty ? "mp4" : src.pathExtension
                    let dst = FileManager.default.temporaryDirectory.appendingPathComponent("pick-\(UUID().uuidString).\(ext)")
                    try? FileManager.default.removeItem(at: dst)
                    do {
                        try FileManager.default.copyItem(at: src, to: dst)
                        DispatchQueue.main.async { self.parent.onPick(.video(dst)) }
                    } catch {
                        DispatchQueue.main.async { self.parent.onPick(.none) }
                    }
                }
            }
        }
    }
}
