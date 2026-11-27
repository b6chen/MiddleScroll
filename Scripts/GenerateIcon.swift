import Cocoa
import CoreGraphics

@main
struct GenerateIcon {
    static let iconEntries: [(name: String, size: Int)] = [
        ("icon_16x16.png", 16),
        ("icon_16x16@2x.png", 32),
        ("icon_32x32.png", 32),
        ("icon_32x32@2x.png", 64),
        ("icon_128x128.png", 128),
        ("icon_128x128@2x.png", 256),
        ("icon_256x256.png", 256),
        ("icon_256x256@2x.png", 512),
        ("icon_512x512.png", 512),
        ("icon_512x512@2x.png", 1024),
    ]

    static func main() throws {
        let outputDir = CommandLine.arguments.dropFirst().first ?? "build/AppIcon.iconset"
        let fm = FileManager.default
        try fm.createDirectory(atPath: outputDir, withIntermediateDirectories: true)

        for entry in iconEntries {
            let data = try renderPNG(pixelSize: entry.size)
            let fileURL = URL(fileURLWithPath: outputDir).appendingPathComponent(entry.name)
            try data.write(to: fileURL)
        }
        print("Generated \(iconEntries.count) iconset PNGs in \(outputDir)")
    }

    private static func renderPNG(pixelSize: Int) throws -> Data {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelSize,
            pixelsHigh: pixelSize,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            throw NSError(domain: "GenerateIcon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to allocate bitmap"])
        }
        rep.size = NSSize(width: pixelSize, height: pixelSize)

        guard let nsCtx = NSGraphicsContext(bitmapImageRep: rep) else {
            throw NSError(domain: "GenerateIcon", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to create graphics context"])
        }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx
        let ctx = nsCtx.cgContext
        ctx.clear(CGRect(x: 0, y: 0, width: pixelSize, height: pixelSize))
        let scale = CGFloat(pixelSize) / 1024.0
        ctx.scaleBy(x: scale, y: scale)
        drawIcon(in: ctx)
        NSGraphicsContext.restoreGraphicsState()

        guard let pngData = rep.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "GenerateIcon", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to encode PNG"])
        }
        return pngData
    }

    private static func srgbColor(_ hex: UInt32, alpha: CGFloat = 1.0) -> CGColor {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        return CGColor(srgbRed: r, green: g, blue: b, alpha: alpha)
    }

    private static func drawIcon(in ctx: CGContext) {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let tileRect = CGRect(x: 100, y: 100, width: 824, height: 824)
        let tilePath = CGPath(roundedRect: tileRect, cornerWidth: 185, cornerHeight: 185, transform: nil)

        // 1. Tile drop shadow
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -16), blur: 28, color: srgbColor(0x000000, alpha: 0.32))
        ctx.addPath(tilePath)
        ctx.setFillColor(srgbColor(0x0F172A))
        ctx.fillPath()
        ctx.restoreGState()

        // 2. Tile diagonal gradient + upper-left radial ambient glow
        ctx.saveGState()
        ctx.addPath(tilePath)
        ctx.clip()

        let bgColors = [srgbColor(0x0F172A), srgbColor(0x1D4ED8), srgbColor(0x0891B2)] as CFArray
        let bgLocations: [CGFloat] = [0.0, 0.56, 1.0]
        if let bgGradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: bgLocations) {
            ctx.drawLinearGradient(
                bgGradient,
                start: CGPoint(x: 100, y: 924),
                end: CGPoint(x: 924, y: 100),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }

        let glowColors = [srgbColor(0x38BDF8, alpha: 0.34), srgbColor(0x38BDF8, alpha: 0.0)] as CFArray
        if let glowGradient = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
            ctx.drawRadialGradient(
                glowGradient,
                startCenter: CGPoint(x: 280, y: 780),
                startRadius: 0,
                endCenter: CGPoint(x: 280, y: 780),
                endRadius: 560,
                options: [.drawsAfterEndLocation]
            )
        }

        // Subtle inner rim highlight
        ctx.addPath(tilePath)
        ctx.setStrokeColor(srgbColor(0xFFFFFF, alpha: 0.22))
        ctx.setLineWidth(5.0)
        ctx.strokePath()
        ctx.restoreGState()

        // 3. Directional 4-way scroll chevrons around the mouse
        drawChevron(
            in: ctx,
            points: [CGPoint(x: 472, y: 794), CGPoint(x: 512, y: 834), CGPoint(x: 552, y: 794)],
            lineWidth: 24,
            alpha: 0.94
        )
        drawChevron(
            in: ctx,
            points: [CGPoint(x: 472, y: 230), CGPoint(x: 512, y: 190), CGPoint(x: 552, y: 230)],
            lineWidth: 24,
            alpha: 0.94
        )
        drawChevron(
            in: ctx,
            points: [CGPoint(x: 256, y: 478), CGPoint(x: 222, y: 512), CGPoint(x: 256, y: 546)],
            lineWidth: 20,
            alpha: 0.62
        )
        drawChevron(
            in: ctx,
            points: [CGPoint(x: 768, y: 478), CGPoint(x: 802, y: 512), CGPoint(x: 768, y: 546)],
            lineWidth: 20,
            alpha: 0.62
        )

        // 4. Minimalist 3-button mouse silhouette
        let mouseRect = CGRect(x: 357, y: 292, width: 310, height: 440)
        let mousePath = CGPath(roundedRect: mouseRect, cornerWidth: 155, cornerHeight: 155, transform: nil)

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 26, color: srgbColor(0x040B1A, alpha: 0.42))
        ctx.addPath(mousePath)
        ctx.setFillColor(srgbColor(0xFFFFFF))
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(mousePath)
        ctx.clip()

        let mouseColors = [srgbColor(0xFFFFFF), srgbColor(0xDCE6F2)] as CFArray
        if let mouseGradient = CGGradient(colorsSpace: colorSpace, colors: mouseColors, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(
                mouseGradient,
                start: CGPoint(x: 512, y: 732),
                end: CGPoint(x: 512, y: 292),
                options: []
            )
        }

        // Delicate button divider lines
        ctx.setStrokeColor(srgbColor(0x94A3B8, alpha: 0.36))
        ctx.setLineWidth(6.0)
        ctx.setLineCap(.round)

        // Horizontal split below top button region
        ctx.move(to: CGPoint(x: 357, y: 536))
        ctx.addLine(to: CGPoint(x: 667, y: 536))
        ctx.strokePath()

        // Vertical button seam above and below wheel
        ctx.move(to: CGPoint(x: 512, y: 732))
        ctx.addLine(to: CGPoint(x: 512, y: 702))
        ctx.move(to: CGPoint(x: 512, y: 562))
        ctx.addLine(to: CGPoint(x: 512, y: 536))
        ctx.strokePath()

        ctx.restoreGState()

        // 5. Highlighted middle scroll wheel pill
        let wheelRect = CGRect(x: 478, y: 562, width: 68, height: 140)
        let wheelPath = CGPath(roundedRect: wheelRect, cornerWidth: 34, cornerHeight: 34, transform: nil)

        // Outer cyan glow around middle wheel
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 22, color: srgbColor(0x22D3EE, alpha: 0.72))
        ctx.addPath(wheelPath)
        ctx.setFillColor(srgbColor(0x0EA5E9))
        ctx.fillPath()
        ctx.restoreGState()

        // Wheel gradient fill
        ctx.saveGState()
        ctx.addPath(wheelPath)
        ctx.clip()
        let wheelColors = [srgbColor(0x67E8F9), srgbColor(0x0284C7)] as CFArray
        if let wheelGradient = CGGradient(colorsSpace: colorSpace, colors: wheelColors, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(
                wheelGradient,
                start: CGPoint(x: 512, y: 702),
                end: CGPoint(x: 512, y: 562),
                options: []
            )
        }

        // Tactile wheel grip ridges
        ctx.setStrokeColor(srgbColor(0xFFFFFF, alpha: 0.55))
        ctx.setLineWidth(5.5)
        ctx.setLineCap(.round)
        for ridgeY in [652.0, 632.0, 612.0] {
            ctx.move(to: CGPoint(x: 496, y: ridgeY))
            ctx.addLine(to: CGPoint(x: 528, y: ridgeY))
        }
        ctx.strokePath()
        ctx.restoreGState()

        // Crisp subtle rim around wheel
        ctx.saveGState()
        ctx.addPath(wheelPath)
        ctx.setStrokeColor(srgbColor(0xFFFFFF, alpha: 0.65))
        ctx.setLineWidth(3.0)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private static func drawChevron(in ctx: CGContext, points: [CGPoint], lineWidth: CGFloat, alpha: CGFloat) {
        guard points.count == 3 else { return }
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -3), blur: 8, color: srgbColor(0x040B1A, alpha: 0.28))
        ctx.setStrokeColor(srgbColor(0xFFFFFF, alpha: alpha))
        ctx.setLineWidth(lineWidth)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.move(to: points[0])
        ctx.addLine(to: points[1])
        ctx.addLine(to: points[2])
        ctx.strokePath()
        ctx.restoreGState()
    }
}
