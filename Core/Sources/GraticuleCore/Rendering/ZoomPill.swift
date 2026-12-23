import AppKit
import QuartzCore

/// The zoom level ("x2") in a pill beside the cursor, shown for half a second after a Z press while
/// the hint bar, which normally shows it, is hidden.
package final class ZoomPill {
    private let background = CAShapeLayer()
    private let text = CATextLayer()
    private let size: CGSize
    private var hideWorkItem: DispatchWorkItem?

    /// `position` places the pill's bottom-left corner, given its size.
    package init(level: ZoomLevel, parentLayer: CALayer, scale: CGFloat, position: (CGSize) -> CGPoint) {
        let label = NSAttributedString(string: "x\(Int(level.rawValue))", attributes: [
            .font: PillRenderer.makeDesignFont(size: 12),
            .foregroundColor: NSColor.white,
            .kern: DesignTokens.Pill.kerning,
        ])
        let textSize = label.size()
        size = CGSize(width: ceil(textSize.width) + 16, height: DesignTokens.Pill.height)

        background.fillColor = DesignTokens.Pill.backgroundColor
        background.path = PillRenderer.squirclePath(rect: CGRect(origin: .zero, size: size), radius: DesignTokens.Pill.cornerRadius)
        PillRenderer.applyShadow(to: background)
        text.string = label
        text.alignmentMode = .center
        text.truncationMode = .none
        text.bounds.size.height = ceil(textSize.height)

        let origin = position(size)
        CATransaction.instant {
            for layer in [background, text] as [CALayer] {
                layer.contentsScale = scale
                layer.opacity = 0
                parentLayer.addSublayer(layer)
            }
            place(at: origin)
        }
        CATransaction.animated(duration: DesignTokens.Animation.fast) { setOpacity(1) }

        let item = DispatchWorkItem { [weak self] in self?.hide() }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: item)
    }

    /// Follow the cursor.
    package func move(_ position: (CGSize) -> CGPoint) {
        let origin = position(size)
        CATransaction.instant { place(at: origin) }
    }

    /// Remove it right away, for a new level's pill to take its place.
    package func remove() {
        hideWorkItem?.cancel()
        CATransaction.instant {
            background.removeFromSuperlayer()
            text.removeFromSuperlayer()
        }
    }

    private func place(at origin: CGPoint) {
        background.frame = CGRect(origin: origin, size: size)
        let height = text.bounds.height
        text.frame = CGRect(x: origin.x, y: round(origin.y + (size.height - height) / 2), width: size.width, height: height)
    }

    private func setOpacity(_ opacity: Float) {
        background.opacity = opacity
        text.opacity = opacity
    }

    private func hide() {
        CATransaction.begin()
        CATransaction.setAnimationDuration(DesignTokens.Animation.fast)
        CATransaction.setCompletionBlock { self.remove() }  // keeps the pill alive until it's gone
        setOpacity(0)
        CATransaction.commit()
    }
}
