// usage: swift icon.swift <out.iconset> : draws the icon at every size
import AppKit
let out = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] { for scale in [1, 2] {
    let px = base * scale, s = CGFloat(px) / 1024
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let box = NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s), shape = NSBezierPath(roundedRect: box, xRadius: 185 * s, yRadius: 185 * s)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow(); shadow.shadowBlurRadius = 24 * s; shadow.shadowOffset = .init(width: 0, height: -10 * s); shadow.shadowColor = .black.withAlphaComponent(0.35); shadow.set()
    NSColor.black.setFill(); shape.fill()
    NSGraphicsContext.restoreGraphicsState()
    shape.addClip()
    NSGradient(starting: NSColor(red: 0.17, green: 0.18, blue: 0.24, alpha: 1), ending: NSColor(red: 0.07, green: 0.07, blue: 0.11, alpha: 1))!.draw(in: box, angle: -90)
    for (radius, part, color) in [(255.0, 0.72, NSColor(red: 0.98, green: 0.62, blue: 0.42, alpha: 1)), (140.0, 0.45, NSColor(red: 0.55, green: 0.80, blue: 0.95, alpha: 1))] {
        for (end, c) in [(1.0, NSColor.white.withAlphaComponent(0.12)), (part, color)] {
            let p = NSBezierPath(); p.lineWidth = 74 * s; p.lineCapStyle = end < 1 ? .round : .butt
            p.appendArc(withCenter: NSPoint(x: box.midX, y: box.midY), radius: radius * s, startAngle: 90, endAngle: 90 - 360 * end, clockwise: true)
            c.setStroke(); p.stroke()
        }
    }
    try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/icon_\(base)x\(base)\(scale == 2 ? "@2x" : "").png"))
} }
