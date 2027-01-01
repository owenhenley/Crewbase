import CoreGraphics
import Foundation
import ImageIO

let side = 1024
let tileInset: CGFloat = 100
let tileSide: CGFloat = 824
let tileCornerRadius: CGFloat = 185

func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(red: red / 255, green: green / 255, blue: blue / 255, alpha: alpha)
}

func roundedTilePath(_ rect: CGRect, radius: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let left = rect.minX
    let right = rect.maxX
    let top = rect.minY
    let bottom = rect.maxY
    let control = radius * 0.55228475

    path.move(to: CGPoint(x: left + radius, y: top))
    path.addLine(to: CGPoint(x: right - radius, y: top))
    path.addCurve(
        to: CGPoint(x: right, y: top + radius),
        control1: CGPoint(x: right - radius + control, y: top),
        control2: CGPoint(x: right, y: top + radius - control)
    )
    path.addLine(to: CGPoint(x: right, y: bottom - radius))
    path.addCurve(
        to: CGPoint(x: right - radius, y: bottom),
        control1: CGPoint(x: right, y: bottom - radius + control),
        control2: CGPoint(x: right - radius + control, y: bottom)
    )
    path.addLine(to: CGPoint(x: left + radius, y: bottom))
    path.addCurve(
        to: CGPoint(x: left, y: bottom - radius),
        control1: CGPoint(x: left + radius - control, y: bottom),
        control2: CGPoint(x: left, y: bottom - radius + control)
    )
    path.addLine(to: CGPoint(x: left, y: top + radius))
    path.addCurve(
        to: CGPoint(x: left + radius, y: top),
        control1: CGPoint(x: left, y: top + radius - control),
        control2: CGPoint(x: left + radius - control, y: top)
    )
    path.closeSubpath()
    return path
}

func drawGlyph(in context: CGContext) {
    let scale = tileSide / 600
    let strokeWidth: CGFloat = 24
    let rings: [(center: CGPoint, outerRadius: CGFloat)] = [
        (CGPoint(x: 196, y: 198), 66),
        (CGPoint(x: 408, y: 198), 60),
        (CGPoint(x: 310, y: 306), 56),
        (CGPoint(x: 400, y: 420), 48),
    ]

    let glyphPath = CGMutablePath()

    func connect(_ startIndex: Int, _ endIndex: Int) {
        let start = rings[startIndex]
        let end = rings[endIndex]
        let dx = end.center.x - start.center.x
        let dy = end.center.y - start.center.y
        let distance = hypot(dx, dy)
        let unit = CGPoint(x: dx / distance, y: dy / distance)
        let overlap = strokeWidth / 2
        glyphPath.move(
            to: CGPoint(
                x: start.center.x + unit.x * (start.outerRadius - overlap),
                y: start.center.y + unit.y * (start.outerRadius - overlap)
            )
        )
        glyphPath.addLine(
            to: CGPoint(
                x: end.center.x - unit.x * (end.outerRadius - overlap),
                y: end.center.y - unit.y * (end.outerRadius - overlap)
            )
        )
    }

    connect(0, 1)
    connect(1, 2)
    connect(2, 3)

    for ring in rings {
        let radius = ring.outerRadius - strokeWidth / 2
        glyphPath.addEllipse(
            in: CGRect(
                x: ring.center.x - radius,
                y: ring.center.y - radius,
                width: radius * 2,
                height: radius * 2
            )
        )
    }

    let strokedPath = glyphPath.copy(
        strokingWithWidth: strokeWidth,
        lineCap: .butt,
        lineJoin: .round,
        miterLimit: 10
    )

    context.saveGState()
    context.translateBy(x: tileInset, y: tileInset)
    context.scaleBy(x: scale, y: scale)
    context.addPath(strokedPath)
    context.clip()

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let gradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [color(48, 126, 246), color(21, 64, 160)] as CFArray,
        locations: [0, 1]
    ) else {
        fatalError("Could not create the icon glyph gradient.")
    }
    context.drawLinearGradient(
        gradient,
        start: CGPoint(x: 130, y: 130),
        end: CGPoint(x: 470, y: 470),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
    context.restoreGState()
}

func renderIcon() -> CGImage {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
    guard let context = CGContext(
        data: nil,
        width: side,
        height: side,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: bitmapInfo
    ) else {
        fatalError("Could not create the icon bitmap context.")
    }

    context.translateBy(x: 0, y: CGFloat(side))
    context.scaleBy(x: 1, y: -1)
    let tileRect = CGRect(x: tileInset, y: tileInset, width: tileSide, height: tileSide)
    let tilePath = roundedTilePath(tileRect, radius: tileCornerRadius)

    context.saveGState()
    context.addPath(tilePath)
    context.setShadow(
        offset: CGSize(width: 0, height: 16),
        blur: 34,
        color: color(12, 32, 64, 0.22)
    )
    context.setFillColor(color(240, 245, 252))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(tilePath)
    context.clip()
    guard let tileGradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [color(253, 254, 255), color(215, 229, 247)] as CFArray,
        locations: [0, 1]
    ) else {
        fatalError("Could not create the icon background gradient.")
    }
    context.drawLinearGradient(
        tileGradient,
        start: CGPoint(x: tileRect.midX, y: tileRect.minY),
        end: CGPoint(x: tileRect.midX, y: tileRect.maxY),
        options: []
    )
    context.restoreGState()

    context.addPath(tilePath)
    context.setStrokeColor(color(185, 204, 230, 0.85))
    context.setLineWidth(2)
    context.strokePath()

    drawGlyph(in: context)
    guard let image = context.makeImage() else {
        fatalError("Could not create the icon image.")
    }
    return image
}

func scaled(_ image: CGImage, to size: Int) -> CGImage {
    guard let context = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fatalError("Could not create the scaled icon context.")
    }
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
    guard let scaledImage = context.makeImage() else {
        fatalError("Could not create the scaled icon image.")
    }
    return scaledImage
}

func writePNG(_ image: CGImage, to url: URL) throws {
    try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    guard let destination = CGImageDestinationCreateWithURL(
        url as CFURL,
        "public.png" as CFString,
        1,
        nil
    ) else {
        fatalError("Could not create the PNG destination for \(url.path).")
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        fatalError("Could not write \(url.path).")
    }
}

func writeICNS(from image: CGImage, to url: URL) throws {
    let iconsetURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("Crewbase-\(UUID().uuidString).iconset", isDirectory: true)
    try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: iconsetURL) }

    let entries: [(name: String, size: Int)] = [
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
    for entry in entries {
        try writePNG(scaled(image, to: entry.size), to: iconsetURL.appendingPathComponent(entry.name))
    }

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    process.arguments = ["-c", "icns", iconsetURL.path, "-o", url.path]
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
        fatalError("iconutil failed with status \(process.terminationStatus).")
    }
}

let scriptURL = URL(fileURLWithPath: #filePath)
let projectRoot = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
let icon = renderIcon()

if let outputPath = CommandLine.arguments.dropFirst().first {
    try writePNG(icon, to: URL(fileURLWithPath: outputPath))
} else {
    try writePNG(icon, to: projectRoot.appendingPathComponent("Resources/AppIcon-1024.png"))
    try writeICNS(from: icon, to: projectRoot.appendingPathComponent("Resources/AppIcon.icns"))
}
