import AppKit

// Renders the Mac Volume Mixer app icon: three thin slider tracks at different
// levels, echoing the app's own redesigned rows, on the standard macOS squircle.

let sizes = [16, 32, 64, 128, 256, 512, 1024]
let outDir = CommandLine.arguments[1]

/// Apple's macOS icon grid: an 824pt squircle centred in a 1024pt canvas.
let squircleRatio: CGFloat = 824.0 / 1024.0
let cornerRatio: CGFloat = 0.225      // of the squircle's own edge
let trackInsetRatio: CGFloat = 0.17   // side padding inside the squircle
let trackHeightRatio: CGFloat = 0.052 // of the squircle's edge
let rowLevels: [CGFloat] = [0.72, 0.34, 0.55]

/// Draws into an explicitly sized bitmap rather than `NSImage.lockFocus()`, which would
/// render at the display's backing scale and silently produce 2x-sized assets.
func makeImage(size: Int) -> NSBitmapImageRep {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: s, height: s)

    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    defer {
        NSGraphicsContext.restoreGraphicsState()
    }

    let ctx = context.cgContext
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    let edge = s * squircleRatio
    let origin = (s - edge) / 2
    let rect = CGRect(x: origin, y: origin, width: edge, height: edge)
    let radius = edge * cornerRatio

    let squircle = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

    // Soft drop shadow, the way macOS icons sit slightly above the surface.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -edge * 0.018),
                  blur: edge * 0.055,
                  color: NSColor.black.withAlphaComponent(0.28).cgColor)
    NSColor.black.setFill()
    squircle.fill()
    ctx.restoreGState()

    // Indigo gradient body.
    ctx.saveGState()
    squircle.addClip()
    let gradient = NSGradient(colors: [
        NSColor(srgbRed: 0.36, green: 0.42, blue: 0.92, alpha: 1),
        NSColor(srgbRed: 0.19, green: 0.21, blue: 0.58, alpha: 1)
    ])
    gradient?.draw(in: rect, angle: -90)

    // Top sheen, so the face reads as glass rather than flat paint.
    let sheen = NSGradient(colors: [
        NSColor.white.withAlphaComponent(0.22),
        NSColor.white.withAlphaComponent(0.0)
    ])
    sheen?.draw(in: CGRect(x: rect.minX, y: rect.midY, width: rect.width, height: rect.height / 2),
                angle: -90)
    ctx.restoreGState()

    // Three slider rows.
    let inset = edge * trackInsetRatio
    let trackWidth = edge - inset * 2
    let trackHeight = max(1, edge * trackHeightRatio)
    let knobRadius = trackHeight * 1.28
    let spacing = edge * 0.20

    for (index, level) in rowLevels.enumerated() {
        let y = rect.midY + spacing - CGFloat(index) * spacing
        let x = rect.minX + inset

        // Unfilled remainder.
        let base = NSBezierPath(roundedRect: CGRect(x: x, y: y - trackHeight / 2,
                                                   width: trackWidth, height: trackHeight),
                                xRadius: trackHeight / 2, yRadius: trackHeight / 2)
        NSColor.white.withAlphaComponent(0.32).setFill()
        base.fill()

        // Filled portion.
        let filledWidth = max(trackHeight, trackWidth * level)
        let fill = NSBezierPath(roundedRect: CGRect(x: x, y: y - trackHeight / 2,
                                                   width: filledWidth, height: trackHeight),
                                xRadius: trackHeight / 2, yRadius: trackHeight / 2)
        NSColor.white.setFill()
        fill.fill()

        // Knob.
        let knobX = x + filledWidth
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -knobRadius * 0.18),
                      blur: knobRadius * 0.5,
                      color: NSColor.black.withAlphaComponent(0.35).cgColor)
        NSColor.white.setFill()
        NSBezierPath(ovalIn: CGRect(x: knobX - knobRadius, y: y - knobRadius,
                                    width: knobRadius * 2, height: knobRadius * 2)).fill()
        ctx.restoreGState()
    }

    return rep
}

for size in sizes {
    let rep = makeImage(size: size)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        FileHandle.standardError.write("failed to encode \(size)\n".data(using: .utf8)!)
        exit(1)
    }
    let url = URL(fileURLWithPath: outDir).appendingPathComponent("icon_\(size).png")
    try! png.write(to: url)
    print("wrote \(url.lastPathComponent)")
}
