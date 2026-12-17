import AppKit

// One symmetric Command glyph. The play mark sits inside its central opening.
func drawMark(pixels: Int) {
    let center = NSAffineTransform()
    center.translateX(by: 512, yBy: 512)
    center.concat()

    let span: CGFloat = 194
    let radius: CGFloat = 78
    let command = NSBezierPath()
    command.move(to: NSPoint(x: -span, y: span - radius))
    for (x, y, angle): (CGFloat, CGFloat, CGFloat) in [
        (span, span, -90), (span, -span, 180), (-span, -span, 90), (-span, span, 0)
    ] {
        command.appendArc(withCenter: NSPoint(x: x, y: y), radius: radius,
                          startAngle: angle, endAngle: angle + 270, clockwise: false)
    }
    command.close()
    command.lineWidth = pixels <= 32 ? 60 : 52
    NSColor.white.set()
    command.stroke()

    // A small optical offset balances the triangle's heavier left edge.
    let play = NSBezierPath()
    play.move(to: NSPoint(x: -36, y: 52))
    play.line(to: NSPoint(x: 54, y: 0))
    play.line(to: NSPoint(x: -36, y: -52))
    play.close()
    play.lineJoinStyle = .round
    play.lineWidth = 18
    play.fill()
    play.stroke()
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let n = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let transform = NSAffineTransform()
        transform.scale(by: CGFloat(n) / 1024)
        transform.concat()
        let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 190, yRadius: 190)
        NSGradient(starting: NSColor(srgbRed: 0.09, green: 0.66, blue: 0.99, alpha: 1),
                   ending: NSColor(srgbRed: 0.12, green: 0.20, blue: 0.75, alpha: 1))!.draw(in: tile, angle: -90)
        drawMark(pixels: n)
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
    }
}
