import Foundation
import CoreGraphics

// MARK: - Coordinate Transformer Protocol

public protocol CoordinateTransformerProtocol: Sendable {
    func visionNormalizedRectToQuartzRect(
        visionBounds: CGRect,
        displayBounds: CGRect
    ) -> CGRect?

    func visionNormalizedRectToQuartzPoint(
        visionBounds: CGRect,
        displayBounds: CGRect
    ) -> CGPoint?

    func visionPixelRectToQuartzPoint(
        pixelRect: CGRect,
        imageSize: CGSize,
        displayBounds: CGRect
    ) -> CGPoint?

    func appKitRectToQuartzRect(
        appKitRect: CGRect,
        primaryScreenHeight: CGFloat
    ) -> CGRect

    func calculateCenterPoint(of rect: CGRect) -> CGPoint
    func isValidNormalizedRect(_ rect: CGRect) -> Bool
}

// MARK: - Coordinate Transformer Implementation

public final class CoordinateTransformer: CoordinateTransformerProtocol, @unchecked Sendable {
    public init() {}

    public func visionNormalizedRectToQuartzRect(
        visionBounds: CGRect,
        displayBounds: CGRect
    ) -> CGRect? {
        guard isValidNormalizedRect(visionBounds) else { return nil }
        guard !displayBounds.width.isNaN, !displayBounds.height.isNaN,
              displayBounds.width > 0, displayBounds.height > 0 else { return nil }

        let quartzX = displayBounds.origin.x + (visionBounds.origin.x * displayBounds.width)
        let quartzWidth = visionBounds.width * displayBounds.width
        let quartzHeight = visionBounds.height * displayBounds.height

        // Vision origin (0,0) is bottom-left, Quartz origin (0,0) is top-left
        let visionTopY = visionBounds.origin.y + visionBounds.height
        let quartzY = displayBounds.origin.y + ((1.0 - visionTopY) * displayBounds.height)

        return CGRect(
            x: quartzX,
            y: quartzY,
            width: quartzWidth,
            height: quartzHeight
        )
    }

    public func visionNormalizedRectToQuartzPoint(
        visionBounds: CGRect,
        displayBounds: CGRect
    ) -> CGPoint? {
        guard let quartzRect = visionNormalizedRectToQuartzRect(
            visionBounds: visionBounds,
            displayBounds: displayBounds
        ) else {
            return nil
        }
        return calculateCenterPoint(of: quartzRect)
    }

    public func visionPixelRectToQuartzPoint(
        pixelRect: CGRect,
        imageSize: CGSize,
        displayBounds: CGRect
    ) -> CGPoint? {
        guard imageSize.width > 0, imageSize.height > 0 else { return nil }

        let normX = pixelRect.origin.x / imageSize.width
        let normY = pixelRect.origin.y / imageSize.height
        let normW = pixelRect.width / imageSize.width
        let normH = pixelRect.height / imageSize.height

        let normRect = CGRect(x: normX, y: normY, width: normW, height: normH)
        return visionNormalizedRectToQuartzPoint(visionBounds: normRect, displayBounds: displayBounds)
    }

    public func appKitRectToQuartzRect(
        appKitRect: CGRect,
        primaryScreenHeight: CGFloat
    ) -> CGRect {
        let quartzY = primaryScreenHeight - (appKitRect.origin.y + appKitRect.height)
        return CGRect(
            x: appKitRect.origin.x,
            y: quartzY,
            width: appKitRect.width,
            height: appKitRect.height
        )
    }

    public func calculateCenterPoint(of rect: CGRect) -> CGPoint {
        CGPoint(x: rect.midX, y: rect.midY)
    }

    public func isValidNormalizedRect(_ rect: CGRect) -> Bool {
        guard !rect.origin.x.isNaN, !rect.origin.y.isNaN,
              !rect.width.isNaN, !rect.height.isNaN,
              !rect.origin.x.isInfinite, !rect.origin.y.isInfinite,
              !rect.width.isInfinite, !rect.height.isInfinite else {
            return false
        }

        let tolerance: CGFloat = 0.001
        let minX = rect.origin.x
        let minY = rect.origin.y
        let maxX = minX + rect.width
        let maxY = minY + rect.height

        return minX >= -tolerance && minY >= -tolerance &&
               maxX <= 1.0 + tolerance && maxY <= 1.0 + tolerance &&
               rect.width >= 0 && rect.height >= 0
    }
}
