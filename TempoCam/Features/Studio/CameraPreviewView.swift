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

    func makeUIView(context: Context) -> PreviewContainerView {
        let view = PreviewContainerView()
        view.backgroundColor = .black
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewContainerView, context: Context) {
        if uiView.previewLayer.session !== session {
            uiView.previewLayer.session = session
        }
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
