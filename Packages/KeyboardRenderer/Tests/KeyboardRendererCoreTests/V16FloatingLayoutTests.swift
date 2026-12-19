import CoreGraphics
import Foundation
import Testing
@testable import KeyboardRendererCore

@Test func floatingLayoutCalculatorComputesAndClampsWidthAndDrag() {
    let bounds = CGRect(x: 0, y: 0, width: 844, height: 260) // Landscape iPhone
    let state = FloatingKeyboardState(isEnabled: true, widthFraction: 0.78, normalizedOriginX: 0.5)

    let layout = FloatingLayoutCalculator.layout(bounds: bounds, topBarHeight: 56, state: state)
    #expect(layout.isFloatingActive == true)
    #expect(layout.dragBarFrame != nil)
    #expect(abs(layout.containerFrame.width - 844 * 0.78) < 1.0)
    #expect(layout.topBarFrame.minY == FloatingLayoutCalculator.dragBarHeightPt)
    #expect(layout.keyAreaFrame.minY == FloatingLayoutCalculator.dragBarHeightPt + 56)
    #expect(layout.containerFrame.minX >= FloatingLayoutCalculator.edgePaddingPt)
    #expect(layout.containerFrame.maxX <= bounds.width - FloatingLayoutCalculator.edgePaddingPt + 0.5)

    // Drag far right clamps cleanly to 1.0.
    let clampedRight = FloatingLayoutCalculator.updatedNormalizedOriginX(
        currentNormalizedX: 0.5,
        dragDeltaX: 2000,
        boundsWidth: bounds.width,
        widthFraction: 0.78
    )
    #expect(clampedRight == 1.0)

    // Drag far left clamps cleanly to 0.0.
    let clampedLeft = FloatingLayoutCalculator.updatedNormalizedOriginX(
        currentNormalizedX: 0.5,
        dragDeltaX: -2000,
        boundsWidth: bounds.width,
        widthFraction: 0.78
    )
    #expect(clampedLeft == 0.0)
}

@Test func floatingLayoutFallsBackToFullWidthOnDisabledOrNarrowBounds() {
    let narrow = CGRect(x: 0, y: 0, width: 280, height: 240)
    let enabled = FloatingKeyboardState(isEnabled: true, widthFraction: 0.75, normalizedOriginX: 0.2)
    let narrowResult = FloatingLayoutCalculator.layout(bounds: narrow, topBarHeight: 56, state: enabled)
    #expect(narrowResult.isFloatingActive == false)
    #expect(narrowResult.containerFrame == narrow)
    #expect(narrowResult.dragBarFrame == nil)

    let wide = CGRect(x: 0, y: 0, width: 430, height: 284)
    let disabled = FloatingKeyboardState(isEnabled: false)
    let disabledResult = FloatingLayoutCalculator.layout(bounds: wide, topBarHeight: 56, state: disabled)
    #expect(disabledResult.isFloatingActive == false)
    #expect(disabledResult.topBarFrame.minY == 0)
}

@Test func floatingStateSanitizesOutOfBoundsAndStepsWidth() {
    let bad = FloatingKeyboardState(isEnabled: true, widthFraction: 2.5, normalizedOriginX: -3.0).sanitized()
    #expect(bad.widthFraction == FloatingKeyboardState.maxWidthFraction)
    #expect(bad.normalizedOriginX == 0.0)

    let step1 = FloatingKeyboardState(isEnabled: true, widthFraction: 0.70).steppedWidth()
    #expect(abs(step1.widthFraction - 0.78) < 0.001)
    let step2 = step1.steppedWidth()
    #expect(abs(step2.widthFraction - 0.85) < 0.001)
    let step3 = step2.steppedWidth()
    #expect(abs(step3.widthFraction - 0.70) < 0.001)
}
