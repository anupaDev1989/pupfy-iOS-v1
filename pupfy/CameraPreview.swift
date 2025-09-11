//
//  CameraPreview.swift
//  pupfy
//
//  Created by Cascade on 9/9/25.
//

import SwiftUI
import AVFoundation
#if canImport(UIKit)
import UIKit
#endif

#if canImport(UIKit)
final class PreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var videoPreviewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    /// Called when user taps the preview. Provides:
    /// - devicePoint: point in AVFoundation's device coordinate space (0..1)
    /// - normalizedViewPoint: point normalized to the view's bounds (0..1) for UI reticle placement
    var onTap: ((CGPoint, CGPoint) -> Void)? = nil

    final class Coordinator: NSObject {
        var parent: CameraPreview
        init(parent: CameraPreview) { self.parent = parent }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard let v = recognizer.view as? PreviewView else { return }
            let viewPoint = recognizer.location(in: v)
            let devicePoint = v.videoPreviewLayer.captureDevicePointConverted(fromLayerPoint: viewPoint)

            // Normalize for SwiftUI overlay placement
            let w = max(v.bounds.width, 1)
            let h = max(v.bounds.height, 1)
            let normalized = CGPoint(x: max(0, min(1, viewPoint.x / w)),
                                     y: max(0, min(1, viewPoint.y / h)))

            parent.onTap?(devicePoint, normalized)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView(frame: .zero)
        view.videoPreviewLayer.videoGravity = .resizeAspectFill
        view.videoPreviewLayer.session = session

        // Guide: Touch-to-Focus workflow step 1 (add tap recognizer on preview)
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        view.addGestureRecognizer(tap)

        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {
        if uiView.videoPreviewLayer.session !== session {
            uiView.videoPreviewLayer.session = session
        }
    }
}
#else
// Fallback for non-UIKit builds (should not be used on iOS targets)
struct CameraPreview: View {
    let session: AVCaptureSession
    var body: some View { Color.black }
}
#endif
