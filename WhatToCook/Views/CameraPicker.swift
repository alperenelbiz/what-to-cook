#if os(iOS)
import AVFoundation
import SwiftUI
import UIKit

/// The system camera for one photo. Offer it only when `CameraPicker.isAvailable` (the simulator has no camera).
/// `onImage` gets the JPEG data of the photo taken; the form scales it afterwards like any picked photo.
struct CameraPicker: UIViewControllerRepresentable {
    let onImage: (Data) -> Void
    @Environment(\.dismiss) private var dismiss

    static var isAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera) && AVCaptureDevice.default(for: .video) != nil
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {
        context.coordinator.parent = self
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        var parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            // Full quality here: PhotoScaler does the one lossy step (1600 px, 0.8).
            // The encode of a 12 MP image runs off the main thread.
            if let image = info[.originalImage] as? UIImage {
                let onImage = parent.onImage
                Task {
                    let data = await Task.detached(priority: .userInitiated) { image.jpegData(compressionQuality: 1) }.value
                    onImage(data ?? Data())      // empty data: the form says "Fotoğraf okunamadı"
                }
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}
#endif
