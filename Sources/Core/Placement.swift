import CoreGraphics
import Foundation

/// Pure geometry for keeping the floating orb on screen and snapping it to edges.
/// `frame` is the whole (transparent) window; `inset` is the transparent margin around the visible orb.
enum Placement {

    /// The screen area that overlaps `frame` the most (the first one if none overlap).
    static func bestArea(for frame: CGRect, in areas: [CGRect]) -> CGRect? {
        var best: CGRect?
        var bestOverlap: CGFloat = -1
        for area in areas {
            let overlap = frame.intersection(area)
            let size: CGFloat = overlap.isNull ? 0 : overlap.width * overlap.height
            if size > bestOverlap {
                bestOverlap = size
                best = area
            }
        }
        return best
    }

    /// Moves the orb fully inside its screen area, `margin` points from the edges at the closest.
    static func clamped(frame: CGRect, inset: CGFloat, areas: [CGRect], margin: CGFloat) -> CGPoint {
        guard let area = bestArea(for: frame, in: areas) else { return frame.origin }
        let orb = frame.insetBy(dx: inset, dy: inset)
        let x = min(max(orb.minX, area.minX + margin), max(area.minX + margin, area.maxX - margin - orb.width))
        let y = min(max(orb.minY, area.minY + margin), max(area.minY + margin, area.maxY - margin - orb.height))
        return CGPoint(x: x - inset, y: y - inset)
    }

    /// Like `clamped`, and also pulls the orb to `margin` from an edge when it is within `threshold` of it.
    static func snapped(frame: CGRect, inset: CGFloat, areas: [CGRect], margin: CGFloat, threshold: CGFloat) -> CGPoint {
        guard let area = bestArea(for: frame, in: areas) else { return frame.origin }
        let orb = frame.insetBy(dx: inset, dy: inset)
        var x = orb.minX
        var y = orb.minY
        if orb.minX - area.minX < threshold {
            x = area.minX + margin
        } else if area.maxX - orb.maxX < threshold {
            x = area.maxX - margin - orb.width
        }
        if orb.minY - area.minY < threshold {
            y = area.minY + margin
        } else if area.maxY - orb.maxY < threshold {
            y = area.maxY - margin - orb.height
        }
        let snappedFrame = CGRect(x: x - inset, y: y - inset, width: frame.width, height: frame.height)
        return clamped(frame: snappedFrame, inset: inset, areas: areas, margin: margin)
    }
}
