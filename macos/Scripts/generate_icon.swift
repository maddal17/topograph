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
    let corner = rect.width * 0.21
    let bgPath = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)

    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()

    // Deep Systems Blueprint CAD gradient (#060B14 -> #0B172A -> #112540)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let gradColors = [
        CGColor(red: 0.024, green: 0.043, blue: 0.078, alpha: 1.0),
        CGColor(red: 0.043, green: 0.090, blue: 0.165, alpha: 1.0),
        CGColor(red: 0.067, green: 0.145, blue: 0.251, alpha: 1.0)
    ] as CFArray
    if let grad = CGGradient(colorsSpace: colorSpace, colors: gradColors, locations: [0.0, 0.52, 1.0]) {
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: rect.minX, y: rect.maxY),
            end: CGPoint(x: rect.maxX, y: rect.minY),
            options: []
        )
    }

    // Subtle CAD minor + major coordinate grid
    let minorStep = rect.width / 12.0
    ctx.setStrokeColor(CGColor(red: 0.133, green: 0.827, blue: 0.933, alpha: 0.055))
    ctx.setLineWidth(max(0.5, s * 0.0025))
    for i in 1..<12 {
        let offset = CGFloat(i) * minorStep
        ctx.move(to: CGPoint(x: rect.minX + offset, y: rect.minY))
        ctx.addLine(to: CGPoint(x: rect.minX + offset, y: rect.maxY))
        ctx.move(to: CGPoint(x: rect.minX, y: rect.minY + offset))
        ctx.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + offset))
    }
    ctx.strokePath()

    let majorStep = rect.width / 4.0
    ctx.setStrokeColor(CGColor(red: 0.133, green: 0.827, blue: 0.933, alpha: 0.13))
    ctx.setLineWidth(max(0.8, s * 0.004))
    for i in 1..<4 {
        let offset = CGFloat(i) * majorStep
        ctx.move(to: CGPoint(x: rect.minX + offset, y: rect.minY))
        ctx.addLine(to: CGPoint(x: rect.minX + offset, y: rect.maxY))
        ctx.move(to: CGPoint(x: rect.minX, y: rect.minY + offset))
        ctx.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + offset))
    }
    ctx.strokePath()

    // Corner CAD drafting registration brackets
    let bracketInset = rect.width * 0.075
    let bracketLen = rect.width * 0.085
    ctx.setStrokeColor(CGColor(red: 0.133, green: 0.827, blue: 0.933, alpha: 0.45))
    ctx.setLineWidth(max(1.0, s * 0.008))
    ctx.setLineCap(.square)
    let bx0 = rect.minX + bracketInset
    let bx1 = rect.maxX - bracketInset
    let by0 = rect.minY + bracketInset
    let by1 = rect.maxY - bracketInset
    // Bottom-left
    ctx.move(to: CGPoint(x: bx0, y: by0 + bracketLen))
    ctx.addLine(to: CGPoint(x: bx0, y: by0))
    ctx.addLine(to: CGPoint(x: bx0 + bracketLen, y: by0))
    // Bottom-right
    ctx.move(to: CGPoint(x: bx1 - bracketLen, y: by0))
    ctx.addLine(to: CGPoint(x: bx1, y: by0))
    ctx.addLine(to: CGPoint(x: bx1, y: by0 + bracketLen))
    // Top-left
    ctx.move(to: CGPoint(x: bx0, y: by1 - bracketLen))
    ctx.addLine(to: CGPoint(x: bx0, y: by1))
    ctx.addLine(to: CGPoint(x: bx0 + bracketLen, y: by1))
    // Top-right
    ctx.move(to: CGPoint(x: bx1 - bracketLen, y: by1))
    ctx.addLine(to: CGPoint(x: bx1, y: by1))
    ctx.addLine(to: CGPoint(x: bx1, y: by1 - bracketLen))
    ctx.strokePath()

    ctx.restoreGState()

    // Crisp cyan metallic hairline border
    ctx.addPath(bgPath)
    ctx.setStrokeColor(CGColor(red: 0.133, green: 0.827, blue: 0.933, alpha: 0.35))
    ctx.setLineWidth(max(1.0, s * 0.014))
    ctx.strokePath()

    // Schematic geometry: Top-left UML/System Node, Bottom-left Process Node, Right BPMN Gateway Diamond
    let topNode = CGRect(x: s * 0.21, y: s * 0.59, width: s * 0.27, height: s * 0.17)
    let bottomNode = CGRect(x: s * 0.21, y: s * 0.23, width: s * 0.29, height: s * 0.17)
    let gatewayCenter = CGPoint(x: s * 0.69, y: s * 0.49)
    let gatewayRadius = s * 0.125

    // Glowing cyan orthogonal traces
    let traceColor = CGColor(red: 0.133, green: 0.827, blue: 0.933, alpha: 0.95)
    let glowColor = CGColor(red: 0.133, green: 0.827, blue: 0.933, alpha: 0.24)

    func strokeOrthogonalTraces() {
        // Top -> Gateway top vertex
        ctx.move(to: CGPoint(x: topNode.maxX, y: topNode.midY))
        ctx.addLine(to: CGPoint(x: gatewayCenter.x, y: topNode.midY))
        ctx.addLine(to: CGPoint(x: gatewayCenter.x, y: gatewayCenter.y + gatewayRadius))

        // Top -> Bottom vertical link
        ctx.move(to: CGPoint(x: topNode.midX, y: topNode.minY))
        ctx.addLine(to: CGPoint(x: topNode.midX, y: bottomNode.maxY))

        // Bottom -> Gateway bottom vertex
        ctx.move(to: CGPoint(x: bottomNode.maxX, y: bottomNode.midY))
        ctx.addLine(to: CGPoint(x: gatewayCenter.x, y: bottomNode.midY))
        ctx.addLine(to: CGPoint(x: gatewayCenter.x, y: gatewayCenter.y - gatewayRadius))
    }

    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    strokeOrthogonalTraces()
    ctx.setStrokeColor(glowColor)
    ctx.setLineWidth(max(2.0, s * 0.055))
    ctx.strokePath()

    strokeOrthogonalTraces()
    ctx.setStrokeColor(traceColor)
    ctx.setLineWidth(max(1.4, s * 0.024))
    ctx.strokePath()

    // Draw dark blueprint schematic nodes with cyan strokes
    func drawBlueprintNode(_ r: CGRect, headerAccent: CGColor) {
        let p = CGPath(roundedRect: r, cornerWidth: s * 0.025, cornerHeight: s * 0.025, transform: nil)
        ctx.addPath(p)
        ctx.setFillColor(CGColor(red: 0.051, green: 0.098, blue: 0.169, alpha: 0.96))
        ctx.fillPath()

        ctx.addPath(p)
        ctx.setStrokeColor(CGColor(red: 0.133, green: 0.827, blue: 0.933, alpha: 0.92))
        ctx.setLineWidth(max(1.0, s * 0.018))
        ctx.strokePath()

        // Internal CAD schematic bars
        if s >= 32 {
            let barH = max(1.0, s * 0.016)
            let bar1 = CGRect(x: r.minX + r.width * 0.14, y: r.maxY - r.height * 0.36, width: r.width * 0.56, height: barH)
            let bar2 = CGRect(x: r.minX + r.width * 0.14, y: r.maxY - r.height * 0.64, width: r.width * 0.40, height: barH)
            ctx.setFillColor(headerAccent)
            ctx.fill(bar1)
            ctx.setFillColor(CGColor(red: 0.561, green: 0.639, blue: 0.749, alpha: 0.65))
            ctx.fill(bar2)
        }
    }

    drawBlueprintNode(topNode, headerAccent: CGColor(red: 0.133, green: 0.827, blue: 0.933, alpha: 0.95))
    drawBlueprintNode(bottomNode, headerAccent: CGColor(red: 0.204, green: 0.827, blue: 0.600, alpha: 0.95))

    // Draw BPMN gateway diamond on the right
    let diamond = CGMutablePath()
    diamond.move(to: CGPoint(x: gatewayCenter.x, y: gatewayCenter.y + gatewayRadius))
    diamond.addLine(to: CGPoint(x: gatewayCenter.x + gatewayRadius, y: gatewayCenter.y))
    diamond.addLine(to: CGPoint(x: gatewayCenter.x, y: gatewayCenter.y - gatewayRadius))
    diamond.addLine(to: CGPoint(x: gatewayCenter.x - gatewayRadius, y: gatewayCenter.y))
    diamond.closeSubpath()

    ctx.addPath(diamond)
    ctx.setFillColor(CGColor(red: 0.063, green: 0.141, blue: 0.235, alpha: 0.98))
    ctx.fillPath()
    ctx.addPath(diamond)
    ctx.setStrokeColor(CGColor(red: 0.133, green: 0.827, blue: 0.933, alpha: 0.98))
    ctx.setLineWidth(max(1.2, s * 0.022))
    ctx.strokePath()

    // Amber center marker inside gateway + glowing token marble on the top trace
    let markerR = s * 0.032
    ctx.setFillColor(CGColor(red: 0.961, green: 0.620, blue: 0.043, alpha: 1.0))
    ctx.fillEllipse(in: CGRect(x: gatewayCenter.x - markerR, y: gatewayCenter.y - markerR, width: markerR * 2, height: markerR * 2))

    let marbleCenter = CGPoint(x: (topNode.maxX + gatewayCenter.x) * 0.52, y: topNode.midY)
    let marbleGlowR = s * 0.052
    let marbleR = s * 0.028
    ctx.setFillColor(CGColor(red: 0.961, green: 0.620, blue: 0.043, alpha: 0.30))
    ctx.fillEllipse(in: CGRect(x: marbleCenter.x - marbleGlowR, y: marbleCenter.y - marbleGlowR, width: marbleGlowR * 2, height: marbleGlowR * 2))
    ctx.setFillColor(CGColor(red: 0.984, green: 0.749, blue: 0.141, alpha: 1.0))
    ctx.fillEllipse(in: CGRect(x: marbleCenter.x - marbleR, y: marbleCenter.y - marbleR, width: marbleR * 2, height: marbleR * 2))

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

for (filename, px) in specs {
    if let data = renderIcon(size: px) {
        try data.write(to: iconsetURL.appendingPathComponent(filename))
    }
}
