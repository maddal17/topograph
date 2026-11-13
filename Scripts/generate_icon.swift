import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count == 2 else {
    fputs("Usage: generate_icon.swift <iconset_dir>\n", stderr)
    exit(1)
}

let iconsetURL = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

func renderIcon(size: Int) -> Data? {
    let s = CGFloat(size)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    guard let ctx = NSGraphicsContext(bitmapImageRep: rep)?.cgContext else {
        NSGraphicsContext.restoreGraphicsState()
        return nil
    }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    let pad = s * 0.08
    let rect = CGRect(x: pad, y: pad, width: s - pad * 2, height: s - pad * 2)
    let corner = rect.width * 0.22
    let bgPath = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)

    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let gradColors = [
        CGColor(red: 0.09, green: 0.14, blue: 0.26, alpha: 1.0),
        CGColor(red: 0.12, green: 0.24, blue: 0.48, alpha: 1.0),
        CGColor(red: 0.15, green: 0.39, blue: 0.72, alpha: 1.0)
    ] as CFArray
    if let grad = CGGradient(colorsSpace: colorSpace, colors: gradColors, locations: [0.0, 0.55, 1.0]) {
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: rect.minX, y: rect.maxY),
            end: CGPoint(x: rect.maxX, y: rect.minY),
            options: []
        )
    }

    // Subtle grid lines
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.06))
    ctx.setLineWidth(max(1.0, s * 0.004))
    let step = rect.width / 6.0
    for i in 1..<6 {
        let offset = CGFloat(i) * step
        ctx.move(to: CGPoint(x: rect.minX + offset, y: rect.minY))
        ctx.addLine(to: CGPoint(x: rect.minX + offset, y: rect.maxY))
        ctx.move(to: CGPoint(x: rect.minX, y: rect.minY + offset))
        ctx.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + offset))
    }
    ctx.strokePath()
    ctx.restoreGState()

    // Outer subtle border
    ctx.addPath(bgPath)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.18))
    ctx.setLineWidth(max(1.0, s * 0.014))
    ctx.strokePath()

    // Draw diagram nodes & orthogonal connectors
    let topNode = CGRect(x: s * 0.22, y: s * 0.60, width: s * 0.28, height: s * 0.17)
    let rightNode = CGRect(x: s * 0.55, y: s * 0.39, width: s * 0.26, height: s * 0.17)
    let bottomNode = CGRect(x: s * 0.22, y: s * 0.20, width: s * 0.30, height: s * 0.17)

    // Connectors
    ctx.setStrokeColor(CGColor(red: 0.45, green: 0.85, blue: 1.0, alpha: 0.95))
    ctx.setLineWidth(max(1.5, s * 0.032))
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)

    // Top -> Right
    ctx.move(to: CGPoint(x: topNode.maxX, y: topNode.midY))
    ctx.addLine(to: CGPoint(x: rightNode.midX, y: topNode.midY))
    ctx.addLine(to: CGPoint(x: rightNode.midX, y: rightNode.maxY + s * 0.015))
    ctx.strokePath()

    // Top -> Bottom
    ctx.move(to: CGPoint(x: topNode.midX, y: topNode.minY))
    ctx.addLine(to: CGPoint(x: topNode.midX, y: bottomNode.maxY + s * 0.015))
    ctx.strokePath()

    // Bottom -> Right
    ctx.move(to: CGPoint(x: bottomNode.maxX, y: bottomNode.midY))
    ctx.addLine(to: CGPoint(x: rightNode.midX, y: bottomNode.midY))
    ctx.addLine(to: CGPoint(x: rightNode.midX, y: rightNode.minY - s * 0.015))
    ctx.strokePath()

    func drawNode(_ r: CGRect, fill: CGColor, accent: CGColor) {
        let p = CGPath(roundedRect: r, cornerWidth: s * 0.035, cornerHeight: s * 0.035, transform: nil)
        ctx.addPath(p)
        ctx.setFillColor(fill)
        ctx.fillPath()

        ctx.addPath(p)
        ctx.setStrokeColor(accent)
        ctx.setLineWidth(max(1.0, s * 0.018))
        ctx.strokePath()
    }

    drawNode(
        topNode,
        fill: CGColor(red: 0.95, green: 0.98, blue: 1.0, alpha: 0.98),
        accent: CGColor(red: 0.35, green: 0.80, blue: 1.0, alpha: 1.0)
    )
    drawNode(
        rightNode,
        fill: CGColor(red: 0.22, green: 0.74, blue: 0.97, alpha: 0.95),
        accent: CGColor(red: 0.88, green: 0.97, blue: 1.0, alpha: 1.0)
    )
    drawNode(
        bottomNode,
        fill: CGColor(red: 0.95, green: 0.98, blue: 1.0, alpha: 0.98),
        accent: CGColor(red: 0.56, green: 0.88, blue: 0.65, alpha: 1.0)
    )

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

for (filename, px) in specs {
    if let data = renderIcon(size: px) {
        try data.write(to: iconsetURL.appendingPathComponent(filename))
    }
}
