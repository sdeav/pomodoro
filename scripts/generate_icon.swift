import AppKit
import CoreGraphics

let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
let canvasSize: CGFloat = 1024
let center = CGPoint(x: 512, y: 512)
let sizes = [16, 32, 64, 128, 256, 512, 1024]

func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: sRGB, components: [
        CGFloat((hex >> 16) & 0xff) / 255,
        CGFloat((hex >> 8) & 0xff) / 255,
        CGFloat(hex & 0xff) / 255,
        alpha,
    ])!
}

func verticalGradient(
    in context: CGContext, top: CGColor, bottom: CGColor, from topY: CGFloat, to bottomY: CGFloat
) {
    let gradient = CGGradient(colorsSpace: sRGB, colors: [top, bottom] as CFArray, locations: nil)!
    context.drawLinearGradient(
        gradient, start: CGPoint(x: 0, y: topY), end: CGPoint(x: 0, y: bottomY),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
}

func tilePath() -> CGPath {
    let path = CGMutablePath()
    let edge: CGFloat = 100
    let farEdge = canvasSize - edge
    // The wider corner transition matches the diagonal setback of a 185 pt radius.
    let corner: CGFloat = 240

    func addCorner(from start: CGPoint, along tangent: CGVector, inward normal: CGVector) {
        func point(_ along: CGFloat, _ inward: CGFloat) -> CGPoint {
            CGPoint(
                x: start.x + corner * (along * tangent.dx + inward * normal.dx),
                y: start.y + corner * (along * tangent.dy + inward * normal.dy)
            )
        }

        // The first two control points stay on the edge for a smooth curvature transition.
        path.addLine(to: start)
        path.addCurve(to: point(0.78, 0.22), control1: point(0.43, 0), control2: point(0.56, 0))
        path.addCurve(to: point(1, 1), control1: point(1, 0.44), control2: point(1, 0.57))
    }

    path.move(to: CGPoint(x: edge + corner, y: farEdge))
    addCorner(from: CGPoint(x: farEdge - corner, y: farEdge),
              along: CGVector(dx: 1, dy: 0), inward: CGVector(dx: 0, dy: -1))
    addCorner(from: CGPoint(x: farEdge, y: edge + corner),
              along: CGVector(dx: 0, dy: -1), inward: CGVector(dx: -1, dy: 0))
    addCorner(from: CGPoint(x: edge + corner, y: edge),
              along: CGVector(dx: -1, dy: 0), inward: CGVector(dx: 0, dy: 1))
    addCorner(from: CGPoint(x: edge, y: farEdge - corner),
              along: CGVector(dx: 0, dy: 1), inward: CGVector(dx: 1, dy: 0))
    path.closeSubpath()
    return path
}

func drawTile(in context: CGContext, scale: CGFloat, compact: Bool) {
    let tile = tilePath()
    context.saveGState()
    // Quartz measures shadows in device space, so scale the offset and blur explicitly.
    context.setShadow(offset: CGSize(width: 0, height: -14 * scale),
                      blur: 22 * scale, color: color(0x000000, alpha: 0.42))
    context.setFillColor(color(0x1E1F23))
    context.addPath(tile)
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(tile)
    context.clip()
    verticalGradient(in: context, top: color(0x34363B), bottom: color(0x1E1F23),
                     from: 924, to: 100)

    if !compact {
        context.setLineWidth(2)
        context.addPath(tile)
        context.replacePathWithStrokedPath()
        context.clip()
        verticalGradient(in: context, top: color(0xFFFFFF, alpha: 0.25),
                         bottom: color(0xFFFFFF, alpha: 0), from: 924, to: 610)
    }
    context.restoreGState()
}

func circle(radius: CGFloat) -> CGRect {
    CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)
}

func clockAngle(_ degrees: CGFloat) -> CGFloat {
    (90 - degrees) * .pi / 180
}

func clockPoint(_ degrees: CGFloat, radius: CGFloat) -> CGPoint {
    let angle = clockAngle(degrees)
    return CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
}

func drawProgress(in context: CGContext, radius: CGFloat, width: CGFloat, halfGap: CGFloat) {
    context.setLineWidth(width)
    context.setLineCap(.round)
    context.setStrokeColor(color(0x16171A))
    context.strokeEllipse(in: circle(radius: radius))

    func drawArc(from start: CGFloat, to end: CGFloat, top: UInt32, bottom: UInt32) {
        context.saveGState()
        context.addArc(center: center, radius: radius, startAngle: clockAngle(start),
                       endAngle: clockAngle(end), clockwise: true)
        context.replacePathWithStrokedPath()
        context.clip()
        verticalGradient(in: context, top: color(top), bottom: color(bottom),
                         from: center.y + radius, to: center.y - radius)
        context.restoreGState()
    }

    let breakStart: CGFloat = 360 * 25 / 30
    drawArc(from: halfGap, to: breakStart - halfGap, top: 0xFF7964, bottom: 0xFC6652)
    drawArc(from: breakStart + halfGap, to: 360 - halfGap, top: 0x52D38E, bottom: 0x42BE79)
}

func drawClock(in context: CGContext, compact: Bool, smallest: Bool) {
    let radius: CGFloat = compact ? 224 : 242
    let face = circle(radius: radius)

    context.saveGState()
    context.addEllipse(in: face)
    context.clip()
    verticalGradient(in: context, top: color(0x2D2F34), bottom: color(0x27292E),
                     from: face.maxY, to: face.minY)
    context.restoreGState()

    context.setLineCap(.round)
    if !compact {
        context.setLineWidth(2.5)
        context.setStrokeColor(color(0xE5EAF5, alpha: 0.10))
        context.strokeEllipse(in: face)

        for hour in 0..<12 {
            let cardinal = hour.isMultiple(of: 3)
            let angle = CGFloat(hour) * 30
            context.setStrokeColor(color(0xF2EFEA, alpha: cardinal ? 0.47 : 0.33))
            context.setLineWidth(cardinal ? 7 : 5)
            context.move(to: clockPoint(angle, radius: cardinal ? 178 : 189))
            context.addLine(to: clockPoint(angle, radius: 205))
            context.strokePath()
        }
    }

    let handColor = color(0xF2EFEA)
    context.setStrokeColor(handColor)
    context.setLineWidth(smallest ? 57 : (compact ? 39 : 15))
    context.move(to: center)
    context.addLine(to: clockPoint(305, radius: compact ? 110 : 102))
    context.strokePath()

    context.setLineWidth(smallest ? 53 : (compact ? 34 : 12))
    context.move(to: center)
    context.addLine(to: clockPoint(58, radius: compact ? 150 : 143))
    context.strokePath()

    context.setFillColor(handColor)
    context.fillEllipse(in: circle(radius: smallest ? 33 : (compact ? 26 : 17)))
}

enum RenderError: LocalizedError {
    case bitmap(Int)
    case png(Int)

    var errorDescription: String? {
        switch self {
        case .bitmap(let size): return "Could not create the \(size) × \(size) sRGB bitmap."
        case .png(let size): return "Could not encode the \(size) × \(size) PNG."
        }
    }
}

func renderIcon(size: Int) throws -> Data {
    guard let pixels = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ), let bitmap = pixels.retagging(with: .sRGB),
       let graphics = NSGraphicsContext(bitmapImageRep: bitmap) else {
        throw RenderError.bitmap(size)
    }

    let context = graphics.cgContext
    let scale = CGFloat(size) / canvasSize
    let compact = size <= 32
    let smallest = size == 16
    context.clear(CGRect(x: 0, y: 0, width: size, height: size))
    context.setShouldAntialias(true)
    context.scaleBy(x: scale, y: scale)

    drawTile(in: context, scale: scale, compact: compact)
    drawProgress(in: context, radius: compact ? 286 : 292,
                 width: smallest ? 83 : (compact ? 70 : 43),
                 halfGap: smallest ? 12.5 : (compact ? 10 : 6.1))
    drawClock(in: context, compact: compact, smallest: smallest)

    guard let png = bitmap.representation(using: .png, properties: [:]) else {
        throw RenderError.png(size)
    }
    return png
}

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("Usage: swift scripts/generate_icon.swift <output-dir>\n".utf8))
    exit(2)
}

let outputDirectory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
do {
    try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
    for size in sizes {
        let output = outputDirectory.appendingPathComponent("icon_\(size).png")
        try renderIcon(size: size).write(to: output, options: .atomic)
    }
} catch {
    FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
    exit(1)
}
