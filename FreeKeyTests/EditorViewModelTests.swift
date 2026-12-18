import CoreGraphics
import Foundation
import ImageIO
import KeyboardCore
import UniformTypeIdentifiers
import XCTest
@testable import FreeKeyApp

@MainActor
final class EditorViewModelTests: XCTestCase {
    func testMoveAndResizeClampToBoundsAndUndoRedoAccurately() throws {
        var preset = StarterTemplates.standard26Key()
        let firstKey = CanvasKeySpec(
            id: UUID(),
            frame: NormalizedRect(x: 0.2, y: 0.2, width: 0.2, height: 0.2),
            label: "A",
            primaryAction: .character("a")
        )
        let anchorKey = CanvasKeySpec(
            id: UUID(),
            frame: NormalizedRect(x: 0.6, y: 0.2, width: 0.2, height: 0.2),
            label: "B",
            primaryAction: .character("b")
        )
        preset.layers[.main] = KeyLayer(id: .main, keys: [firstKey, anchorKey])

        let viewModel = EditorViewModel(preset: preset)
        let canvasSize = CGSize(width: 400, height: 250)
        viewModel.magneticSnapEnabled = false
        viewModel.selectedKeyID = firstKey.id

        // Continuous drag gesture produces exactly one undo snapshot.
        viewModel.beginKeyTransform()
        viewModel.moveSelectedKey(translation: CGSize(width: 40, height: 25), canvasSize: canvasSize)
        viewModel.moveSelectedKey(translation: CGSize(width: 80, height: 50), canvasSize: canvasSize)
        viewModel.endKeyTransform()

        let movedFrame = try XCTUnwrap(viewModel.selectedKey?.frame)
        XCTAssertEqual(movedFrame.x, 0.4, accuracy: 1e-6)
        XCTAssertEqual(movedFrame.y, 0.4, accuracy: 1e-6)
        XCTAssertEqual(movedFrame.width, 0.2, accuracy: 1e-6)
        XCTAssertEqual(movedFrame.height, 0.2, accuracy: 1e-6)
        XCTAssertTrue(viewModel.canUndo)

        viewModel.undo()
        XCTAssertEqual(viewModel.selectedKey?.frame, firstKey.frame)
        XCTAssertFalse(viewModel.canUndo)
        XCTAssertTrue(viewModel.canRedo)

        viewModel.redo()
        let redoneMove = try XCTUnwrap(viewModel.selectedKey?.frame)
        XCTAssertEqual(redoneMove.x, 0.4, accuracy: 1e-6)
        XCTAssertEqual(redoneMove.y, 0.4, accuracy: 1e-6)

        // Move far outside bounds clamps inside [0, 1].
        viewModel.moveSelectedKey(translation: CGSize(width: 1000, height: 1000), canvasSize: canvasSize)
        let clampedMove = try XCTUnwrap(viewModel.selectedKey?.frame)
        XCTAssertEqual(clampedMove.x, 0.8, accuracy: 1e-6)
        XCTAssertEqual(clampedMove.y, 0.8, accuracy: 1e-6)

        // Resize past minimum size clamps to NormalizedRect.minWidth / minHeight.
        viewModel.resizeSelectedKey(
            handle: .topLeft,
            translation: CGSize(width: 500, height: 500),
            canvasSize: canvasSize
        )
        let clampedResize = try XCTUnwrap(viewModel.selectedKey?.frame)
        XCTAssertEqual(clampedResize.width, NormalizedRect.minWidth, accuracy: 1e-6)
        XCTAssertEqual(clampedResize.height, NormalizedRect.minHeight, accuracy: 1e-6)
        XCTAssertEqual(clampedResize.x + clampedResize.width, 1.0, accuracy: 1e-6)
        XCTAssertEqual(clampedResize.y + clampedResize.height, 1.0, accuracy: 1e-6)

        // Undo resize, then redo resize.
        viewModel.undo()
        let restoredAfterResizeUndo = try XCTUnwrap(viewModel.selectedKey?.frame)
        XCTAssertEqual(restoredAfterResizeUndo.width, 0.2, accuracy: 1e-6)
        XCTAssertEqual(restoredAfterResizeUndo.height, 0.2, accuracy: 1e-6)

        viewModel.redo()
        let restoredAfterResizeRedo = try XCTUnwrap(viewModel.selectedKey?.frame)
        XCTAssertEqual(restoredAfterResizeRedo.width, NormalizedRect.minWidth, accuracy: 1e-6)
        XCTAssertEqual(restoredAfterResizeRedo.height, NormalizedRect.minHeight, accuracy: 1e-6)
    }

    func testMagneticSnapAndOverlapWarnings() throws {
        var preset = StarterTemplates.standard26Key()
        let moving = CanvasKeySpec(
            id: UUID(),
            frame: NormalizedRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2),
            label: "M",
            primaryAction: .character("m")
        )
        let other = CanvasKeySpec(
            id: UUID(),
            frame: NormalizedRect(x: 0.5, y: 0.1, width: 0.2, height: 0.2),
            label: "O",
            primaryAction: .character("o")
        )
        preset.layers[.main] = KeyLayer(id: .main, keys: [moving, other])

        let viewModel = EditorViewModel(preset: preset)
        viewModel.magneticSnapEnabled = true
        viewModel.selectedKeyID = moving.id

        // Move right edge to 0.495 (2 pt left of 0.5 on 400pt width) -> snaps to 0.5 and reports vertical guide.
        viewModel.beginKeyTransform()
        viewModel.moveSelectedKey(translation: CGSize(width: 78, height: 0), canvasSize: CGSize(width: 400, height: 200))
        let snapped = try XCTUnwrap(viewModel.selectedKey?.frame)
        XCTAssertEqual(snapped.x + snapped.width, 0.5, accuracy: 1e-6)
        XCTAssertTrue(viewModel.alignmentGuides.contains { $0.axis == .vertical && abs($0.position - 0.5) < 1e-6 })
        XCTAssertTrue(viewModel.overlappingKeyIDs.isEmpty)

        // Move further right to overlap `other`.
        viewModel.moveSelectedKey(translation: CGSize(width: 120, height: 0), canvasSize: CGSize(width: 400, height: 200))
        XCTAssertTrue(viewModel.overlappingKeyIDs.contains(other.id))
        viewModel.endKeyTransform()
        XCTAssertTrue(viewModel.alignmentGuides.isEmpty)
        XCTAssertTrue(viewModel.overlappingKeyIDs.contains(other.id))
    }

    func testSelectingAnotherKeyMidTransformEndsPreviousGesture() throws {
        var preset = StarterTemplates.standard26Key()
        let firstKey = CanvasKeySpec(
            id: UUID(),
            frame: NormalizedRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2),
            label: "1",
            primaryAction: .character("1")
        )
        let secondKey = CanvasKeySpec(
            id: UUID(),
            frame: NormalizedRect(x: 0.6, y: 0.5, width: 0.2, height: 0.2),
            label: "2",
            primaryAction: .character("2")
        )
        preset.layers[.main] = KeyLayer(id: .main, keys: [firstKey, secondKey])

        let viewModel = EditorViewModel(preset: preset)
        let canvasSize = CGSize(width: 400, height: 200)
        viewModel.magneticSnapEnabled = false
        viewModel.selectedKeyID = firstKey.id

        // Start dragging firstKey, then simulate cancelled drag followed by tapping secondKey.
        viewModel.beginKeyTransform()
        viewModel.moveSelectedKey(translation: CGSize(width: 40, height: 20), canvasSize: canvasSize)
        viewModel.selectKey(at: CGPoint(x: 280, y: 120), in: canvasSize)
        XCTAssertEqual(viewModel.selectedKeyID, secondKey.id)

        // Dragging secondKey must use secondKey's own frame, not firstKey's stale gestureInitialFrame.
        viewModel.beginKeyTransform()
        viewModel.moveSelectedKey(translation: CGSize(width: 20, height: 10), canvasSize: canvasSize)
        viewModel.endKeyTransform()

        let movedSecond = try XCTUnwrap(viewModel.selectedKey?.frame)
        XCTAssertEqual(movedSecond.x, 0.65, accuracy: 1e-6)
        XCTAssertEqual(movedSecond.y, 0.55, accuracy: 1e-6)
        XCTAssertEqual(movedSecond.width, 0.2, accuracy: 1e-6)
        XCTAssertEqual(movedSecond.height, 0.2, accuracy: 1e-6)

        // Undo reverts secondKey move cleanly without losing firstKey's earlier move.
        viewModel.undo()
        XCTAssertEqual(viewModel.selectedKey?.frame, secondKey.frame)
        let firstAfterUndo = try XCTUnwrap(viewModel.draft.layers[.main]?.keys.first { $0.id == firstKey.id }?.frame)
        XCTAssertEqual(firstAfterUndo.x, 0.2, accuracy: 1e-6)
        XCTAssertEqual(firstAfterUndo.y, 0.2, accuracy: 1e-6)
    }

    func testAddAndDeleteCustomKeyAreUndoable() throws {
        let preset = StarterTemplates.standard26Key()
        let initialCount = preset.layers[.main]?.keys.count ?? 0
        let viewModel = EditorViewModel(preset: preset)

        let added = viewModel.addCustomKey(label: "表情", action: .insertText("😊"))
        XCTAssertEqual(viewModel.draft.layers[.main]?.keys.count, initialCount + 1)
        XCTAssertEqual(viewModel.selectedKeyID, added.id)
        XCTAssertEqual(viewModel.selectedKey?.label, "表情")
        XCTAssertEqual(viewModel.selectedKey?.primaryAction, .insertText("😊"))

        viewModel.deleteSelectedKey()
        XCTAssertEqual(viewModel.draft.layers[.main]?.keys.count, initialCount)
        XCTAssertNil(viewModel.selectedKeyID)

        // Undo delete restores the added key.
        viewModel.undo()
        XCTAssertEqual(viewModel.draft.layers[.main]?.keys.count, initialCount + 1)
        XCTAssertTrue(viewModel.draft.layers[.main]?.keys.contains(where: { $0.id == added.id }) == true)

        // Undo add restores initial count.
        viewModel.undo()
        XCTAssertEqual(viewModel.draft.layers[.main]?.keys.count, initialCount)

        // Redo add restores custom key.
        viewModel.redo()
        XCTAssertEqual(viewModel.draft.layers[.main]?.keys.count, initialCount + 1)
    }

    func testResetToSafeDefaultPreservesIdentityAndName() throws {
        var preset = StarterTemplates.oneHandedRight()
        let customID = UUID()
        preset.id = customID
        preset.name = "我的专属布局"
        preset.canvas.portraitHeight = 320
        preset.layers[.main]?.keys.removeAll()

        let viewModel = EditorViewModel(preset: preset)
        viewModel.resetToSafeDefault()

        let standard = StarterTemplates.standard26Key()
        XCTAssertEqual(viewModel.draft.id, customID)
        XCTAssertEqual(viewModel.draft.name, "我的专属布局")
        XCTAssertEqual(viewModel.draft.layers, standard.layers)
        XCTAssertEqual(viewModel.draft.canvas, standard.canvas)
        XCTAssertEqual(viewModel.draft.skin, standard.skin)

        viewModel.undo()
        XCTAssertEqual(viewModel.draft.layers[.main]?.keys.count, 0)
        XCTAssertEqual(viewModel.draft.canvas.portraitHeight, 320)
    }

    func testSetBackgroundImageDownsamples4000x3000ToAtMost1290pxAnd1MB() async throws {
        let largeImageData = try makeLargeTestImageData(width: 4000, height: 3000)
        let viewModel = EditorViewModel(preset: StarterTemplates.standard26Key())

        try await viewModel.setBackgroundImage(largeImageData, forLight: true)

        guard case let .image(assetName, _, _, _) = viewModel.draft.skin.light.background else {
            return XCTFail("Expected light background to become .image")
        }
        let persisted = viewModel.assetsToPersist()
        let savedJPEG = try XCTUnwrap(persisted[assetName])
        XCTAssertLessThanOrEqual(savedJPEG.count, 1 * 1024 * 1024, "Expected JPEG <= 1 MB, got \(savedJPEG.count) bytes")

        let source = try XCTUnwrap(CGImageSourceCreateWithData(savedJPEG as CFData, nil))
        let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        let pixelWidth = try XCTUnwrap(props[kCGImagePropertyPixelWidth] as? Int)
        let pixelHeight = try XCTUnwrap(props[kCGImagePropertyPixelHeight] as? Int)
        XCTAssertLessThanOrEqual(pixelWidth, 1290)
        XCTAssertLessThanOrEqual(pixelHeight, 1290)
        XCTAssertEqual(pixelWidth, 1290)
        XCTAssertEqual(pixelHeight, 968, accuracy: 2)

        let resolvedURL = try XCTUnwrap(viewModel.assetURL(for: assetName))
        XCTAssertTrue(FileManager.default.fileExists(atPath: resolvedURL.path))
    }

    // MARK: - Helpers

    private func makeLargeTestImageData(width: Int, height: Int) throws -> Data {
        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)
        // Deterministic pseudo-random pattern so JPEG compression has realistic entropy.
        var seed: UInt64 = 0x1234_5678_9ABC_DEF0
        for y in 0..<height {
            let rowOffset = y * bytesPerRow
            for x in stride(from: 0, to: width, by: 4) {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                let r = UInt8((seed >> 32) & 0xFF)
                let g = UInt8((seed >> 40) & 0xFF)
                let b = UInt8((seed >> 48) & 0xFF)
                for dx in 0..<min(4, width - x) {
                    let i = rowOffset + (x + dx) * 4
                    pixels[i] = r
                    pixels[i + 1] = g
                    pixels[i + 2] = b
                    pixels[i + 3] = 255
                }
            }
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        let cgImage = try XCTUnwrap(
            pixels.withUnsafeMutableBytes { buffer in
                CGContext(
                    data: buffer.baseAddress,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: bytesPerRow,
                    space: colorSpace,
                    bitmapInfo: bitmapInfo
                )?.makeImage()
            }
        )

        let data = NSMutableData()
        let destination = try XCTUnwrap(
            CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        )
        CGImageDestinationAddImage(
            destination,
            cgImage,
            [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary
        )
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return data as Data
    }
}
