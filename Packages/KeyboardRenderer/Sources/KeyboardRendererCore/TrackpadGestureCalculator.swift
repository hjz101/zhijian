import CoreGraphics
import Foundation

/// Pure drag accumulator for full-canvas cursor trackpad mode.
/// Converts continuous `(deltaX, deltaY)` pan increments into discrete horizontal
/// character steps and vertical line steps with dominant-axis damping.
public final class TrackpadGestureCalculator {
    public let horizontalStepPt: CGFloat
    public let verticalStepPt: CGFloat

    private var accumulatorX: CGFloat = 0
    private var accumulatorY: CGFloat = 0

    public init(horizontalStepPt: CGFloat = 9.0, verticalStepPt: CGFloat = 22.0) {
        self.horizontalStepPt = (horizontalStepPt.isFinite && horizontalStepPt > 0) ? horizontalStepPt : 9.0
        self.verticalStepPt = (verticalStepPt.isFinite && verticalStepPt > 0) ? verticalStepPt : 22.0
    }

    public func reset() {
        accumulatorX = 0
        accumulatorY = 0
    }

    public func update(deltaX: CGFloat, deltaY: CGFloat) -> (horizontalSteps: Int, verticalSteps: Int) {
        guard deltaX.isFinite, deltaY.isFinite else { return (0, 0) }

        let absX = abs(deltaX)
        let absY = abs(deltaY)

        // Damp minor axis on clearly directional drags so horizontal panning doesn't jump lines.
        if absX > absY * 1.5 {
            accumulatorX += deltaX
            accumulatorY *= 0.5
        } else if absY > absX * 1.5 {
            accumulatorY += deltaY
            accumulatorX *= 0.5
        } else {
            accumulatorX += deltaX
            accumulatorY += deltaY
        }

        let hSteps = Int(accumulatorX / horizontalStepPt)
        if hSteps != 0 {
            accumulatorX -= CGFloat(hSteps) * horizontalStepPt
        }

        let vSteps = Int(accumulatorY / verticalStepPt)
        if vSteps != 0 {
            accumulatorY -= CGFloat(vSteps) * verticalStepPt
        }

        return (hSteps, vSteps)
    }
}
