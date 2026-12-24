import Foundation

package struct EdgeHit {
    package let distance: CGFloat        // points from the cursor's pixel (`DirectionalEdges.origin`) to the edge
    package let borderAbsorbed: Bool     // true if a 1px border is counted in this measurement

    package init(distance: CGFloat, borderAbsorbed: Bool = false) {
        self.distance = distance
        self.borderAbsorbed = borderAbsorbed
    }
}

package struct DirectionalEdges {
    package let cursorPosition: CGPoint  // AX coords
    /// The top-left corner of the pixel under the cursor (AX coords). Every distance is measured
    /// from here, not from the cursor, which can be anywhere on that pixel: `origin.x - left.distance`
    /// is exactly where the left edge is. Draw from it, or lines end up to a pixel off their edges.
    package let origin: CGPoint
    package let left: EdgeHit?
    package let right: EdgeHit?
    package let top: EdgeHit?
    package let bottom: EdgeHit?

    /// The edge in `direction`, nil when the line runs to the screen edge.
    package func edge(_ direction: EdgeDetector.Direction) -> EdgeHit? {
        switch direction {
        case .left:   return left
        case .right:  return right
        case .top:    return top
        case .bottom: return bottom
        }
    }
}
