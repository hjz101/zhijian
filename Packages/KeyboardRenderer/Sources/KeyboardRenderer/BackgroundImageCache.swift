#if canImport(UIKit)
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UIKit

/// Memory-bounded background & keycap texture image loader using ImageIO downsampling
/// and optional Gaussian blur. Keeps decoded pixel buffers sized to the keyboard viewport
/// to stay safely inside iOS extension limits.
public final class BackgroundImageCache: @unchecked Sendable {
    private static let sharedLock = NSLock()
    private nonisolated(unsafe) static var sharedInstance: BackgroundImageCache?

    public static var shared: BackgroundImageCache {
        sharedLock.lock()
        defer { sharedLock.unlock() }
        if let existing = sharedInstance {
            return existing
        }
        let created = BackgroundImageCache()
        sharedInstance = created
        return created
    }

    /// Purges the shared cache only if it was already initialized, avoiding allocation during memory warnings.
    public static func purgeIfInitialized() {
        sharedLock.lock()
        let existing = sharedInstance
        sharedLock.unlock()
        existing?.purge()
    }

    private let cache = NSCache<NSString, UIImage>()
    private let keycapTextureCache = NSCache<NSString, UIImage>()
    private let contextLock = NSLock()
    private var ciContext: CIContext?

    public init(totalCostLimitBytes: Int = 8 * 1024 * 1024, countLimit: Int = 2) {
        cache.totalCostLimit = max(1, totalCostLimitBytes)
        cache.countLimit = max(1, countLimit)
        keycapTextureCache.totalCostLimit = 2 * 1024 * 1024
        keycapTextureCache.countLimit = 16
    }

    /// Loads a downsampled (and optionally blurred) background image capped to `targetSize * scale`.
    public func loadBackground(
        assetURL: URL,
        targetSize: CGSize,
        scale: CGFloat,
        blurRadius: Double
    ) -> UIImage? {
        guard targetSize.width.isFinite, targetSize.height.isFinite,
              targetSize.width > 0, targetSize.height > 0,
              scale.isFinite, scale > 0 else {
            return nil
        }

        let clampedScale = max(1.0, scale)
        let maxDimension = max(1, Int(ceil(max(targetSize.width, targetSize.height) * clampedScale)))
        let clampedBlur = (blurRadius.isFinite ? min(max(blurRadius, 0.0), 40.0) : 0.0)
        let fileSignature = Self.fileSignature(for: assetURL)
        let cacheKey = "\(assetURL.standardizedFileURL.path)|\(fileSignature)|\(maxDimension)|\(String(format: "%.1f", clampedScale))|\(String(format: "%.1f", clampedBlur))" as NSString

        if let cached = cache.object(forKey: cacheKey) {
            return cached
        }

        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false,
        ]
        guard let source = CGImageSourceCreateWithURL(assetURL as CFURL, sourceOptions as CFDictionary) else {
            return nil
        }

        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxDimension,
        ]
        guard var cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else {
            return nil
        }

        if clampedBlur > 0.05,
           let blurred = applyGaussianBlur(to: cgImage, radius: clampedBlur * Double(clampedScale)) {
            cgImage = blurred
        }

        let image = UIImage(cgImage: cgImage, scale: clampedScale, orientation: .up)
        let cost = max(1, cgImage.bytesPerRow * cgImage.height)
        cache.setObject(image, forKey: cacheKey, cost: cost)
        return image
    }

    /// Loads a downsampled keycap texture capped at `maxPixelSize` (default 256 px) inside a 2 MB / 16-entry cache.
    public func loadKeycapTexture(
        assetURL: URL,
        maxPixelSize: Int = 256,
        scale: CGFloat
    ) -> UIImage? {
        guard scale.isFinite, scale > 0 else { return nil }
        let clampedScale = max(1.0, scale)
        let clampedPixels = min(max(32, maxPixelSize), 256)
        let fileSignature = Self.fileSignature(for: assetURL)
        let cacheKey = "tex|\(assetURL.standardizedFileURL.path)|\(fileSignature)|\(clampedPixels)" as NSString

        if let cached = keycapTextureCache.object(forKey: cacheKey) {
            return cached
        }

        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(assetURL as CFURL, sourceOptions as CFDictionary) else {
            return nil
        }

        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: clampedPixels,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else {
            return nil
        }

        let image = UIImage(cgImage: cgImage, scale: clampedScale, orientation: .up)
        let cost = max(1, cgImage.bytesPerRow * cgImage.height)
        keycapTextureCache.setObject(image, forKey: cacheKey, cost: cost)
        return image
    }

    /// Drops all cached decoded background & keycap texture images and releases any lazily created `CIContext`.
    public func purge() {
        cache.removeAllObjects()
        keycapTextureCache.removeAllObjects()
        contextLock.lock()
        ciContext = nil
        contextLock.unlock()
    }

    private func applyGaussianBlur(to cgImage: CGImage, radius: Double) -> CGImage? {
        let input = CIImage(cgImage: cgImage)
        guard let filter = CIFilter(name: "CIGaussianBlur") else { return nil }
        filter.setValue(input.clampedToExtent(), forKey: kCIInputImageKey)
        filter.setValue(radius, forKey: kCIInputRadiusKey)
        guard let output = filter.outputImage?.cropped(to: input.extent) else { return nil }
        return obtainCIContext().createCGImage(output, from: input.extent)
    }

    private func obtainCIContext() -> CIContext {
        contextLock.lock()
        defer { contextLock.unlock() }
        if let existing = ciContext {
            return existing
        }
        let created = CIContext(options: [.cacheIntermediates: false])
        ciContext = created
        return created
    }

    private static func fileSignature(for url: URL) -> String {
        guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]) else {
            return "0:0"
        }
        let timestamp = Int64(values.contentModificationDate?.timeIntervalSince1970 ?? 0)
        let size = values.fileSize ?? 0
        return "\(timestamp):\(size)"
    }
}
#endif
