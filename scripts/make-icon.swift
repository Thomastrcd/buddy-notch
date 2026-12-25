// Draws the Buddy Notch app icon (a night-blue squircle, the notch island, a little buddy) → .iconset PNGs.
// Usage: swift scripts/make-icon.swift <out.iconset>
import AppKit

let out = CommandLine.arguments[1]
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

func draw(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let inset = s * 0.1, r = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    // Squircle with a night gradient
    let tile = NSBezierPath(roundedRect: r, xRadius: r.width * 0.225, yRadius: r.width * 0.225)
    NSGradient(colors: [NSColor(red: 0.16, green: 0.18, blue: 0.42, alpha: 1), NSColor(red: 0.05, green: 0.05, blue: 0.14, alpha: 1)])!
        .draw(in: tile, angle: -90)
    NSGraphicsContext.saveGraphicsState(); tile.addClip()
    // Soft glow under the island
    NSGradient(colors: [NSColor(red: 0.55, green: 0.45, blue: 1, alpha: 0.45), .clear])!
        .draw(fromCenter: NSPoint(x: r.midX, y: r.maxY - r.height * 0.3), radius: 0,
              toCenter: NSPoint(x: r.midX, y: r.maxY - r.height * 0.3), radius: r.width * 0.45, options: [])
    NSGraphicsContext.restoreGraphicsState()
    // Notch island hanging from the top
    let iw = r.width * 0.62, ih = r.height * 0.2
    let island = NSBezierPath(roundedRect: NSRect(x: r.midX - iw / 2, y: r.maxY - ih - r.height * 0.08, width: iw, height: ih),
                              xRadius: ih / 2, yRadius: ih / 2)
    NSColor.black.setFill(); island.fill()
    NSColor(white: 1, alpha: 0.18).setStroke(); island.lineWidth = max(1, s / 256); island.stroke()
    // Buddy: round orange body, two eyes, little legs
    let bw = r.width * 0.34, bx = r.midX - bw / 2, by = r.minY + r.height * 0.2
    NSColor(white: 1, alpha: 0.9).setFill()
    for dx in [-0.18, 0.18] {
        NSBezierPath(roundedRect: NSRect(x: r.midX + bw * CGFloat(dx) - bw * 0.06, y: by - bw * 0.16, width: bw * 0.12, height: bw * 0.25),
                     xRadius: bw * 0.06, yRadius: bw * 0.06).fill()
    }
    let body = NSBezierPath(roundedRect: NSRect(x: bx, y: by, width: bw, height: bw * 0.9), xRadius: bw * 0.4, yRadius: bw * 0.4)
    NSGradient(colors: [NSColor(red: 1, green: 0.62, blue: 0.35, alpha: 1), NSColor(red: 0.93, green: 0.4, blue: 0.22, alpha: 1)])!
        .draw(in: body, angle: -90)
    NSColor(white: 0.08, alpha: 1).setFill()
    for dx in [-0.17, 0.17] {
        NSBezierPath(ovalIn: NSRect(x: r.midX + bw * CGFloat(dx) - bw * 0.07, y: by + bw * 0.42, width: bw * 0.14, height: bw * 0.2)).fill()
    }
    // Sparkle in the island (an agent at work)
    let c = NSPoint(x: r.midX - iw * 0.3, y: r.maxY - ih / 2 - r.height * 0.08), k = ih * 0.3
    let star = NSBezierPath()
    star.move(to: NSPoint(x: c.x, y: c.y + k)); star.curve(to: NSPoint(x: c.x + k, y: c.y), controlPoint1: NSPoint(x: c.x + k * 0.15, y: c.y + k * 0.15), controlPoint2: NSPoint(x: c.x + k * 0.15, y: c.y + k * 0.15))
    star.curve(to: NSPoint(x: c.x, y: c.y - k), controlPoint1: NSPoint(x: c.x + k * 0.15, y: c.y - k * 0.15), controlPoint2: NSPoint(x: c.x + k * 0.15, y: c.y - k * 0.15))
    star.curve(to: NSPoint(x: c.x - k, y: c.y), controlPoint1: NSPoint(x: c.x - k * 0.15, y: c.y - k * 0.15), controlPoint2: NSPoint(x: c.x - k * 0.15, y: c.y - k * 0.15))
    star.curve(to: NSPoint(x: c.x, y: c.y + k), controlPoint1: NSPoint(x: c.x - k * 0.15, y: c.y + k * 0.15), controlPoint2: NSPoint(x: c.x - k * 0.15, y: c.y + k * 0.15))
    NSColor(red: 1, green: 0.62, blue: 0.35, alpha: 1).setFill(); star.fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try! draw(base).write(to: URL(fileURLWithPath: "\(out)/icon_\(base)x\(base).png"))
    try! draw(base * 2).write(to: URL(fileURLWithPath: "\(out)/icon_\(base)x\(base)@2x.png"))
}
