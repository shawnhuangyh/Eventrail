import SwiftUI
import VisionKit

/// The system's document camera, for a paper ticket or the slip a serial code
/// is printed on: it finds the paper's edges and squares it up — which keeps a
/// ticket's columns straight for ``TicketScan`` as a photo held at an angle
/// would not — and hands back each page taken, read like a picture from Photos
/// and not kept.
struct DocumentCamera: UIViewControllerRepresentable {
    /// The pages taken, or none where the reader cancelled.
    let done: ([Data]) -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let camera = VNDocumentCameraViewController()
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ camera: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let done: ([Data]) -> Void

        init(done: @escaping ([Data]) -> Void) {
            self.done = done
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController,
                                          didFinishWith scan: VNDocumentCameraScan) {
            done((0..<scan.pageCount).compactMap { scan.imageOfPage(at: $0).jpegData(compressionQuality: 0.9) })
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            done([])
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController,
                                          didFailWithError error: any Error) {
            done([])
        }
    }
}
