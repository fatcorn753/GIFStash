import AppKit
import CoreGraphics
import Foundation

// MARK: - 1024px Icon Specification Constants

private enum Canvas {
    static let size: Int = 1024
    static let dimension: CGFloat = 1024
    static let center = CGPoint(x: 512, y: 512)
    static let gradientStart = CGPoint(x: 0, y: 1024)
    static let gradientEnd = CGPoint(x: 1024, y: 0)
}

private struct ColorStop {
    let location: CGFloat
    let red: CGFloat
    let green: CGFloat
    let blue: CGFloat
    let alpha: CGFloat

    var cgColor: CGColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha).cgColor
    }
}

private struct ShadowSpec {
    let offset: CGSize
    let blur: CGFloat
    let color: CGColor
}

private struct CardSpec {
    let center: CGPoint
    let size: CGSize
    let cornerRadius: CGFloat
    let angleDegrees: CGFloat
    let alpha: CGFloat
}

private struct TraySpec {
    let left: CGFloat
    let right: CGFloat
    let bottom: CGFloat
    let top: CGFloat
    let sideThickness: CGFloat
    let bottomThickness: CGFloat
    let outerCornerRadius: CGFloat
    let innerCornerRadius: CGFloat
}

private enum PlanA {
    static let backgroundStops: [ColorStop] = [
        ColorStop(location: 0.00, red: 0.25, green: 0.20, blue: 0.88, alpha: 1.0),
        ColorStop(location: 0.50, red: 0.56, green: 0.22, blue: 0.82, alpha: 1.0),
        ColorStop(location: 1.00, red: 0.94, green: 0.28, blue: 0.62, alpha: 1.0),
    ]

    static let cardSize = CGSize(width: 510, height: 560)
    static let cardCornerRadius: CGFloat = 74

    static let cards: [CardSpec] = [
        CardSpec(
            center: Canvas.center,
            size: cardSize,
            cornerRadius: cardCornerRadius,
            angleDegrees: 16,
            alpha: 0.68
        ),
        CardSpec(
            center: Canvas.center,
            size: cardSize,
            cornerRadius: cardCornerRadius,
            angleDegrees: 8,
            alpha: 0.85
        ),
        CardSpec(
            center: Canvas.center,
            size: cardSize,
            cornerRadius: cardCornerRadius,
            angleDegrees: 0,
            alpha: 1.00
        ),
    ]

    static let cardShadow = ShadowSpec(
        offset: CGSize(width: 0, height: -12),
        blur: 28,
        color: NSColor(srgbRed: 0.14, green: 0.04, blue: 0.30, alpha: 0.28).cgColor
    )

    static let playTriangleRadius: CGFloat = 132
    static let playTriangleCornerRadius: CGFloat = 22
}

private enum PlanB {
    static let backgroundStops: [ColorStop] = [
        ColorStop(location: 0.00, red: 0.05, green: 0.09, blue: 0.28, alpha: 1.0),
        ColorStop(location: 0.52, red: 0.08, green: 0.28, blue: 0.60, alpha: 1.0),
        ColorStop(location: 1.00, red: 0.06, green: 0.66, blue: 0.93, alpha: 1.0),
    ]

    static let tray = TraySpec(
        left: 164,
        right: 860,
        bottom: 180,
        top: 448,
        sideThickness: 74,
        bottomThickness: 78,
        outerCornerRadius: 92,
        innerCornerRadius: 46
    )

    static let trayShadow = ShadowSpec(
        offset: CGSize(width: 0, height: -14),
        blur: 30,
        color: NSColor(srgbRed: 0.02, green: 0.05, blue: 0.18, alpha: 0.36).cgColor
    )

    static let fallingCard = CardSpec(
        center: CGPoint(x: 512, y: 588),
        size: CGSize(width: 380, height: 370),
        cornerRadius: 64,
        angleDegrees: -6,
        alpha: 1.0
    )

    static let cardShadow = ShadowSpec(
        offset: CGSize(width: 0, height: -14),
        blur: 32,
        color: NSColor(srgbRed: 0.02, green: 0.05, blue: 0.18, alpha: 0.35).cgColor
    )

    static let playTriangleRadius: CGFloat = 112
    static let playTriangleCornerRadius: CGFloat = 20
}

private enum IconError: LocalizedError {
    case contextCreationFailed
    case imageExtractionFailed
    case pngEncodingFailed

    var errorDescription: String? {
        switch self {
        case .contextCreationFailed:
            return "Failed to create 1024x1024 CGContext."
        case .imageExtractionFailed:
            return "Failed to create CGImage from CGContext."
        case .pngEncodingFailed:
            return "Failed to encode CGImage as PNG."
        }
    }
}

// MARK: - CoreGraphics & PNG Helpers

private func createCanvasContext(size: Int) throws -> CGContext {
    guard
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
        let context = CGContext(
            data: nil,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    else {
        throw IconError.contextCreationFailed
    }
    return context
}

private func saveContextAsPNG(_ context: CGContext, to url: URL) throws {
    guard let cgImage = context.makeImage() else {
        throw IconError.imageExtractionFailed
    }
    let bitmapRep = NSBitmapImageRep(cgImage: cgImage)
    guard let pngData = bitmapRep.representation(using: .png, properties: [:]) else {
        throw IconError.pngEncodingFailed
    }
    try pngData.write(to: url)
}

private func degreesToRadians(_ degrees: CGFloat) -> CGFloat {
    degrees * .pi / 180.0
}

private func drawLinearGradient(
    in context: CGContext,
    stops: [ColorStop],
    start: CGPoint,
    end: CGPoint
) {
    guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return }
    let colors = stops.map(\.cgColor) as CFArray
    let locations = stops.map(\.location)
    guard let gradient = CGGradient(
        colorsSpace: colorSpace,
        colors: colors,
        locations: locations
    ) else {
        return
    }
    context.drawLinearGradient(
        gradient,
        start: start,
        end: end,
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
}

private func drawBackgroundGradient(in context: CGContext, stops: [ColorStop]) {
    context.saveGState()
    context.clip(to: CGRect(x: 0, y: 0, width: Canvas.dimension, height: Canvas.dimension))
    drawLinearGradient(
        in: context,
        stops: stops,
        start: Canvas.gradientStart,
        end: Canvas.gradientEnd
    )
    context.restoreGState()
}

// MARK: - Shape Drawing Functions

private func drawRoundedCard(
    in context: CGContext,
    spec: CardSpec,
    shadow: ShadowSpec
) {
    let localRect = CGRect(
        x: -spec.size.width * 0.5,
        y: -spec.size.height * 0.5,
        width: spec.size.width,
        height: spec.size.height
    )
    let cardPath = CGPath(
        roundedRect: localRect,
        cornerWidth: spec.cornerRadius,
        cornerHeight: spec.cornerRadius,
        transform: nil
    )

    context.saveGState()
    context.translateBy(x: spec.center.x, y: spec.center.y)
    context.rotate(by: degreesToRadians(spec.angleDegrees))
    context.setShadow(offset: shadow.offset, blur: shadow.blur, color: shadow.color)
    context.setFillColor(NSColor(srgbRed: 1, green: 1, blue: 1, alpha: spec.alpha).cgColor)
    context.addPath(cardPath)
    context.fillPath()
    context.restoreGState()
}

private func makeRoundedPlayTrianglePath(
    radius: CGFloat,
    cornerRadius: CGFloat
) -> CGPath {
    let sin60 = sqrt(3.0) * 0.5
    let p0 = CGPoint(x: radius, y: 0)
    let p1 = CGPoint(x: -radius * 0.5, y: radius * sin60)
    let p2 = CGPoint(x: -radius * 0.5, y: -radius * sin60)
    let startMid = CGPoint(x: (p2.x + p0.x) * 0.5, y: (p2.y + p0.y) * 0.5)

    let path = CGMutablePath()
    path.move(to: startMid)
    path.addArc(tangent1End: p0, tangent2End: p1, radius: cornerRadius)
    path.addArc(tangent1End: p1, tangent2End: p2, radius: cornerRadius)
    path.addArc(tangent1End: p2, tangent2End: p0, radius: cornerRadius)
    path.closeSubpath()
    return path
}

private func drawGradientPlayTriangle(
    in context: CGContext,
    center: CGPoint,
    angleDegrees: CGFloat,
    radius: CGFloat,
    cornerRadius: CGFloat,
    backgroundStops: [ColorStop]
) {
    let localPath = makeRoundedPlayTrianglePath(radius: radius, cornerRadius: cornerRadius)
    var transform = CGAffineTransform(translationX: center.x, y: center.y)
        .rotated(by: degreesToRadians(angleDegrees))
    guard let canvasPath = localPath.copy(using: &transform) else { return }

    context.saveGState()
    context.addPath(canvasPath)
    context.clip()
    drawLinearGradient(
        in: context,
        stops: backgroundStops,
        start: Canvas.gradientStart,
        end: Canvas.gradientEnd
    )
    context.restoreGState()
}

private func makeTrayPath(spec: TraySpec) -> CGPath {
    let capRadius = spec.sideThickness * 0.5
    let capBaseY = spec.top - capRadius
    let innerLeft = spec.left + spec.sideThickness
    let innerRight = spec.right - spec.sideThickness
    let innerBottom = spec.bottom + spec.bottomThickness

    let path = CGMutablePath()
    path.move(to: CGPoint(x: spec.left, y: capBaseY))

    path.addArc(
        center: CGPoint(x: spec.left + capRadius, y: capBaseY),
        radius: capRadius,
        startAngle: .pi,
        endAngle: 0,
        clockwise: true
    )

    path.addArc(
        tangent1End: CGPoint(x: innerLeft, y: innerBottom),
        tangent2End: CGPoint(x: innerRight, y: innerBottom),
        radius: spec.innerCornerRadius
    )
    path.addArc(
        tangent1End: CGPoint(x: innerRight, y: innerBottom),
        tangent2End: CGPoint(x: innerRight, y: capBaseY),
        radius: spec.innerCornerRadius
    )
    path.addLine(to: CGPoint(x: innerRight, y: capBaseY))

    path.addArc(
        center: CGPoint(x: spec.right - capRadius, y: capBaseY),
        radius: capRadius,
        startAngle: .pi,
        endAngle: 0,
        clockwise: true
    )

    path.addArc(
        tangent1End: CGPoint(x: spec.right, y: spec.bottom),
        tangent2End: CGPoint(x: spec.left, y: spec.bottom),
        radius: spec.outerCornerRadius
    )
    path.addArc(
        tangent1End: CGPoint(x: spec.left, y: spec.bottom),
        tangent2End: CGPoint(x: spec.left, y: capBaseY),
        radius: spec.outerCornerRadius
    )
    path.closeSubpath()
    return path
}

private func drawTray(
    in context: CGContext,
    spec: TraySpec,
    shadow: ShadowSpec
) {
    let trayPath = makeTrayPath(spec: spec)
    context.saveGState()
    context.setShadow(offset: shadow.offset, blur: shadow.blur, color: shadow.color)
    context.setFillColor(NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1.0).cgColor)
    context.addPath(trayPath)
    context.fillPath()
    context.restoreGState()
}

// MARK: - Icon Renderers

private func renderIconA(to url: URL) throws {
    let context = try createCanvasContext(size: Canvas.size)
    drawBackgroundGradient(in: context, stops: PlanA.backgroundStops)

    for card in PlanA.cards {
        drawRoundedCard(in: context, spec: card, shadow: PlanA.cardShadow)
    }

    if let frontCard = PlanA.cards.last {
        drawGradientPlayTriangle(
            in: context,
            center: frontCard.center,
            angleDegrees: frontCard.angleDegrees,
            radius: PlanA.playTriangleRadius,
            cornerRadius: PlanA.playTriangleCornerRadius,
            backgroundStops: PlanA.backgroundStops
        )
    }

    try saveContextAsPNG(context, to: url)
}

private func renderIconB(to url: URL) throws {
    let context = try createCanvasContext(size: Canvas.size)
    drawBackgroundGradient(in: context, stops: PlanB.backgroundStops)

    drawTray(in: context, spec: PlanB.tray, shadow: PlanB.trayShadow)
    drawRoundedCard(in: context, spec: PlanB.fallingCard, shadow: PlanB.cardShadow)
    drawGradientPlayTriangle(
        in: context,
        center: PlanB.fallingCard.center,
        angleDegrees: PlanB.fallingCard.angleDegrees,
        radius: PlanB.playTriangleRadius,
        cornerRadius: PlanB.playTriangleCornerRadius,
        backgroundStops: PlanB.backgroundStops
    )

    try saveContextAsPNG(context, to: url)
}

// MARK: - Entry Point

private func parseOutputDirectory() -> URL {
    let args = CommandLine.arguments
    guard args.count == 2, !args[1].isEmpty else {
        fputs("Usage: swift make-icon.swift <output-directory>\n", stderr)
        exit(1)
    }
    return URL(fileURLWithPath: args[1], isDirectory: true)
}

private func main() {
    let outputDir = parseOutputDirectory()
    do {
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
        try renderIconA(to: outputDir.appendingPathComponent("iconA.png"))
        try renderIconB(to: outputDir.appendingPathComponent("iconB.png"))
    } catch {
        fputs("Error: \(error.localizedDescription)\n", stderr)
        exit(1)
    }
}

main()
