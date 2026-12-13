import AppKit

let out = CommandLine.arguments[1]
try! FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

for (size, name) in [(16, "16x16"), (32, "16x16@2x"), (32, "32x32"), (64, "32x32@2x"), (128, "128x128"), (256, "128x128@2x"), (256, "256x256"), (512, "256x256@2x"), (512, "512x512"), (1024, "512x512@2x")] {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let scale = CGFloat(size) / 1024
    let transform = NSAffineTransform()
    transform.scale(by: scale)
    transform.concat()

    func rounded(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
    }
    func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor { NSColor(red: r / 255, green: g / 255, blue: b / 255, alpha: a) }

    let base = rounded(100, 100, 824, 824, 186)
    NSGradient(colors: [rgb(99, 91, 255), rgb(36, 27, 94)])!.draw(in: base, angle: -90)

    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.shadowBlurRadius = 40 * scale
    shadow.shadowOffset = NSSize(width: 0, height: -18 * scale)
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    rgb(17, 16, 32).setFill()
    rounded(196, 230, 632, 500, 72).fill()
    NSGraphicsContext.restoreGraphicsState()

    rgb(255, 255, 255).setFill()
    NSBezierPath(ovalIn: NSRect(x: 484, y: 778, width: 56, height: 56)).fill()
    rgb(52, 211, 153).setFill()
    NSBezierPath(ovalIn: NSRect(x: 498, y: 792, width: 28, height: 28)).fill()

    rgb(255, 255, 255, 0.35).setFill()
    rounded(288, 616, 448, 44, 22).fill()
    rgb(255, 190, 60).setFill()
    rounded(334, 506, 434, 58, 29).fill()
    let marker = NSBezierPath()
    marker.move(to: NSPoint(x: 236, y: 576))
    marker.line(to: NSPoint(x: 298, y: 535))
    marker.line(to: NSPoint(x: 236, y: 494))
    marker.close()
    marker.fill()
    rgb(255, 255, 255, 0.75).setFill()
    rounded(288, 406, 380, 44, 22).fill()
    rgb(255, 255, 255, 0.4).setFill()
    rounded(334, 306, 356, 44, 22).fill()

    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/icon_\(name).png"))
}
