import Foundation
#if canImport(CoreGraphics)
import CoreGraphics // CGRect(x:y:width:height:); Linux has it in Foundation
#endif

/// The square cut out of a picture for a playlist cover: desktop's `CoverCrop`, the same rules.
/// The centre is a fraction of the picture's size.
public struct CoverCrop: Equatable, Sendable {
    public static let maxZoom = 4.0
    public private(set) var zoom = 1.0
    public private(set) var centerX = 0.5
    public private(set) var centerY = 0.5

    public init() {}

    /// The square's side in picture pixels: the whole short edge at zoom 1
    public func side(_ picture: CGSize) -> Double { min(picture.width, picture.height) / zoom }

    /// The square itself, in picture pixels
    public func square(_ picture: CGSize) -> CGRect {
        let side = side(picture)
        return CGRect(x: centerX * picture.width - side / 2, y: centerY * picture.height - side / 2, width: side, height: side)
    }

    /// Moved by a drag of [dx], [dy] on a preview [view] points wide. The picture follows the finger.
    public func panned(_ dx: Double, _ dy: Double, view: Double, _ picture: CGSize) -> CoverCrop {
        let perPoint = side(picture) / view
        var c = self
        c.centerX -= dx * perPoint / picture.width
        c.centerY -= dy * perPoint / picture.height
        return c.inside(picture)
    }

    public func zoomed(to zoom: Double, _ picture: CGSize) -> CoverCrop {
        var c = self
        c.zoom = min(max(zoom, 1), Self.maxZoom)
        return c.inside(picture)
    }

    /// Pushed back so the square never leaves the picture
    private func inside(_ picture: CGSize) -> CoverCrop {
        func hold(_ center: Double, _ half: Double) -> Double { half >= 0.5 ? 0.5 : min(max(center, half), 1 - half) }
        var c = self
        c.centerX = hold(centerX, side(picture) / 2 / picture.width)
        c.centerY = hold(centerY, side(picture) / 2 / picture.height)
        return c
    }
}
