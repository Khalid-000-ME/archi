import AppKit

/// archi's own mark: the "A" on its black tile, drawn from the same geometry as
/// `assets/archi-logo.svg` on a 512 grid.
enum ArchiMark {

    static let ink = NSColor(srgbRed: 0xF5 / 255, green: 0xF3 / 255, blue: 0xEF / 255, alpha: 1)
    static let bow = NSColor(srgbRed: 0xD9 / 255, green: 0x77 / 255, blue: 0x57 / 255, alpha: 1)
    static let tile = NSColor(srgbRed: 0x0A / 255, green: 0x0A / 255, blue: 0x0B / 255, alpha: 1)

    /// The mark as an image `side` points square, rendered at `scale` for the
    /// display. Drawn once and handed to a layer, so animating it costs nothing.
    static func image(side: CGFloat, scale: CGFloat = 3) -> CGImage? {
        let pixels = Int(side * scale)
        guard let ctx = CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        ctx.scaleBy(x: scale, y: scale)
        // Work in the logo's own y-down 512 space.
        let unit = side / 512
        ctx.translateBy(x: 0, y: side)
        ctx.scaleBy(x: unit, y: -unit)

        ctx.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: 512, height: 512),
                           cornerWidth: 112, cornerHeight: 112, transform: nil))
        ctx.setFillColor(tile.cgColor)
        ctx.fillPath()

        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        ctx.setStrokeColor(ink.cgColor)
        ctx.setLineWidth(40)
        ctx.move(to: CGPoint(x: 128, y: 396))
        ctx.addLine(to: CGPoint(x: 256, y: 116))
        ctx.addLine(to: CGPoint(x: 384, y: 396))
        ctx.strokePath()

        // The crossbar is a shallow bow hanging from its ends.
        ctx.setStrokeColor(bow.cgColor)
        ctx.setLineWidth(34)
        ctx.move(to: CGPoint(x: 178, y: 310))
        ctx.addQuadCurve(to: CGPoint(x: 334, y: 310), control: CGPoint(x: 256, y: 356))
        ctx.strokePath()

        return ctx.makeImage()
    }
}
