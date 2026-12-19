import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import UIKit

/// Local-only CoreImage QR generator and image-based QR decoder (zero third-party dependencies).
enum QRCodeUtility {
    /// Generates a crisp nearest-neighbor-scaled QR `UIImage` for the given UTF-8 payload.
    /// Automatically steps error correction from `"M"` down to `"L"` when payload exceeds 1,200 bytes.
    static func generateQRImage(from payload: String, scale: CGFloat = 6.0) -> UIImage? {
        guard !payload.isEmpty, let data = payload.data(using: .utf8) else {
            return nil
        }

        let filter = CIFilter.qrCodeGenerator()
        filter.message = data
        filter.correctionLevel = data.count > 1_200 ? "L" : "M"

        guard let outputImage = filter.outputImage else {
            return nil
        }

        let safeScale = max(1.0, scale)
        // Add a quiet zone around the QR matrix so Vision/CoreImage detectors reliably read it.
        let extent = outputImage.extent.integral
        guard extent.width > 0, extent.height > 0 else { return nil }

        let context = CIContext()
        guard let cgImage = context.createCGImage(outputImage, from: extent) else {
            return nil
        }

        let quietModules: CGFloat = 4.0
        let totalWidth = (extent.width + quietModules * 2) * safeScale
        let totalHeight = (extent.height + quietModules * 2) * safeScale
        let targetSize = CGSize(width: totalWidth, height: totalHeight)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: targetSize))

            let cgCtx = ctx.cgContext
            cgCtx.interpolationQuality = .none
            let drawRect = CGRect(
                x: quietModules * safeScale,
                y: quietModules * safeScale,
                width: extent.width * safeScale,
                height: extent.height * safeScale
            )
            cgCtx.draw(cgImage, in: drawRect)
        }
    }

    /// Decodes the first QR code payload found in raw image data (e.g., Photos selection or PNG/JPEG).
    static func decodeQRCode(from imageData: Data) -> String? {
        guard let ciImage = CIImage(data: imageData) else {
            return nil
        }
        return decodeQRCode(from: ciImage)
    }

    /// Decodes the first QR code payload found in a `UIImage`.
    static func decodeQRCode(from image: UIImage) -> String? {
        if let ciImage = CIImage(image: image) {
            return decodeQRCode(from: ciImage)
        }
        if let cgImage = image.cgImage {
            return decodeQRCode(from: CIImage(cgImage: cgImage))
        }
        return nil
    }

    private static func decodeQRCode(from ciImage: CIImage) -> String? {
        let context = CIContext()
        let detector = CIDetector(
            ofType: CIDetectorTypeQRCode,
            context: context,
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        )
        let features = detector?.features(in: ciImage) ?? []
        for case let qrFeature as CIQRCodeFeature in features {
            if let message = qrFeature.messageString, !message.isEmpty {
                return message
            }
        }
        return nil
    }
}
