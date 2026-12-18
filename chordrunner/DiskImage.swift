import AppKit

// Finder supplies the two live icons and their labels.
for scale in [1, 2] {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 600 * scale,
        pixelsHigh: 340 * scale, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let transform = NSAffineTransform()
    transform.scale(by: CGFloat(scale))
    transform.concat()
    let bounds = NSRect(x: 0, y: 0, width: 600, height: 340)
    let navy = NSColor(srgbRed: 0.09, green: 0.18, blue: 0.33, alpha: 1)
    let blue = NSColor(srgbRed: 0.12, green: 0.40, blue: 0.88, alpha: 1)
    let sky = NSColor(srgbRed: 0.86, green: 0.93, blue: 1, alpha: 1)
    NSGradient(starting: .white, ending: sky)!.draw(in: bounds, angle: -90)
    func label(_ string: String, y: CGFloat, size: CGFloat, weight: NSFont.Weight) {
        let text = NSAttributedString(string: string, attributes: [
            .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: navy])
        text.draw(at: NSPoint(x: (600 - text.size().width) / 2, y: y))
    }
    label("Drag ChordRunner to Applications", y: 272, size: 23, weight: .semibold)
    label("Then open ChordRunner from Applications.", y: 35, size: 15, weight: .medium)
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 269, y: 186))
    arrow.line(to: NSPoint(x: 330, y: 186))
    arrow.move(to: NSPoint(x: 311, y: 205))
    arrow.line(to: NSPoint(x: 330, y: 186))
    arrow.line(to: NSPoint(x: 311, y: 167))
    arrow.lineWidth = 6
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    blue.setStroke()
    arrow.stroke()
    NSGraphicsContext.restoreGraphicsState()
    let path = scale == 1 ? "build/Install.png" : "build/Install@2x.png"
    try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
