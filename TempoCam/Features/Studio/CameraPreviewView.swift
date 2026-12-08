import AVFoundation
import SwiftUI
import UIKit

final class PreviewContainerView: UIView {
    override class var layerClass: AnyClass {
        AVCaptureVideoPreviewLayer.self
    }

    var previewLayer: AVCaptureVideoPreviewLayer {
        layer as! AVCaptureVideoPreviewLayer
    }
}

struct CameraPreviewRepresentable: UIViewRepresentable {
    let session: AVCaptureSession
    var onTapToFocus: ((_ viewPoint: CGPoint, _ devicePoint: CGPoint) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(onTapToFocus: onTapToFocus)
    }

    func makeUIView(context: Context) -> PreviewContainerView {
        let view = PreviewContainerView()
        view.backgroundColor = .black
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        view.addGestureRecognizer(tap)
        context.coordinator.previewView = view
        return view
    }

    func updateUIView(_ uiView: PreviewContainerView, context: Context) {
        context.coordinator.onTapToFocus = onTapToFocus
        if uiView.previewLayer.session !== session {
            uiView.previewLayer.session = session
        }
    }

    final class Coordinator: NSObject {
        weak var previewView: PreviewContainerView?
        var onTapToFocus: ((_ viewPoint: CGPoint, _ devicePoint: CGPoint) -> Void)?

        init(onTapToFocus: ((_ viewPoint: CGPoint, _ devicePoint: CGPoint) -> Void)?) {
            self.onTapToFocus = onTapToFocus
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let view = previewView else { return }
            let location = gesture.location(in: view)
            let devicePoint = view.previewLayer.captureDevicePointConverted(fromLayerPoint: location)
            onTapToFocus?(location, devicePoint)
        }
    }
}

/// Subtle Halide-style optical focus bracket that fades cleanly after tapping the viewfinder.
struct FocusReticleView: View {
    let point: CGPoint

    var body: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .stroke(TempoTheme.viewfinderInk.opacity(0.92), lineWidth: 1.5)
            .frame(width: 58, height: 58)
            .overlay {
                Circle()
                    .fill(TempoTheme.viewfinderRec)
                    .frame(width: 4, height: 4)
            }
            .position(point)
            .allowsHitTesting(false)
    }
}

/// Clean optical viewfinder backdrop used strictly on iOS Simulator where hardware camera feeds are unavailable.
struct SimulatorViewfinderBackdrop: View {
    let pieceTitle: String
    let instrument: InstrumentCategory

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.08, green: 0.08, blue: 0.095),
                    Color(red: 0.03, green: 0.03, blue: 0.038),
                    Color.black,
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // Subtle architectural camera viewfinder framing brackets
            GeometryReader { geo in
                let inset: CGFloat = 28
                let len: CGFloat = 22
                let rect = CGRect(
                    x: inset,
                    y: geo.size.height * 0.18,
                    width: geo.size.width - inset * 2,
                    height: geo.size.height * 0.56
                )
                Path { p in
                    // Top-left
                    p.move(to: CGPoint(x: rect.minX, y: rect.minY + len))
                    p.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
                    p.addLine(to: CGPoint(x: rect.minX + len, y: rect.minY))
                    // Top-right
                    p.move(to: CGPoint(x: rect.maxX - len, y: rect.minY))
                    p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
                    p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + len))
                    // Bottom-left
                    p.move(to: CGPoint(x: rect.minX, y: rect.maxY - len))
                    p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
                    p.addLine(to: CGPoint(x: rect.minX + len, y: rect.maxY))
                    // Bottom-right
                    p.move(to: CGPoint(x: rect.maxX - len, y: rect.maxY))
                    p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                    p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - len))
                }
                .stroke(TempoTheme.viewfinderInk.opacity(0.16), lineWidth: 1.2)
            }

            VStack(spacing: 8) {
                Image(systemName: instrument.symbolName)
                    .font(.system(size: 32, weight: .light))
                    .foregroundStyle(TempoTheme.viewfinderInk.opacity(0.32))
                Text("Camera preview active on iPhone")
                    .font(TempoType.caption)
                    .foregroundStyle(TempoTheme.viewfinderMuted.opacity(0.72))
            }
            .offset(y: -24)
        }
        .ignoresSafeArea()
    }
}
