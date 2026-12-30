import AppKit
import Foundation

let outputPath = CommandLine.arguments.dropFirst().first
    ?? "Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"
let size = 1024

guard let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: size,
    pixelsHigh: size,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bitmapFormat: [],
    bytesPerRow: 0,
    bitsPerPixel: 0
) else {
    fatalError("Unable to create icon bitmap")
}

guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
    fatalError("Unable to create icon graphics context")
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context

func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(red: red, green: green, blue: blue, alpha: alpha)
}

func roundedRect(_ rect: NSRect, radius: CGFloat, fill: NSColor, stroke: NSColor? = nil, lineWidth: CGFloat = 0) {
    let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    fill.setFill()
    path.fill()
    if let stroke, lineWidth > 0 {
        stroke.setStroke()
        path.lineWidth = lineWidth
        path.stroke()
    }
}

let terracotta = color(0.788, 0.392, 0.259)
let terracottaDeep = color(0.650, 0.245, 0.165)
let parchment = color(0.961, 0.957, 0.929)
let nearBlack = color(0.078, 0.078, 0.075)

// Full-bleed color gives the system mask a clean edge at every icon size.
terracotta.setFill()
NSRect(x: 0, y: 0, width: size, height: size).fill()

// A quiet secondary layer makes the archive box read as a solid object.
roundedRect(
    NSRect(x: 142, y: 128, width: 740, height: 756),
    radius: 104,
    fill: terracottaDeep
)

// Archive body and lid.
roundedRect(
    NSRect(x: 174, y: 160, width: 676, height: 704),
    radius: 86,
    fill: parchment,
    stroke: nearBlack,
    lineWidth: 24
)

nearBlack.setFill()
NSRect(x: 174, y: 486, width: 676, height: 24).fill()

// Three simple archive bands keep the metaphor legible at small sizes.
for y in [292, 350, 408] {
    roundedRect(
        NSRect(x: 286, y: CGFloat(y), width: 452, height: 24),
        radius: 12,
        fill: terracotta
    )
}

/// Lock shackle.
let shackle = NSBezierPath()
shackle.move(to: NSPoint(x: 414, y: 574))
shackle.line(to: NSPoint(x: 414, y: 646))
shackle.curve(to: NSPoint(x: 614, y: 646), controlPoint1: NSPoint(x: 414, y: 782), controlPoint2: NSPoint(x: 614, y: 782))
shackle.line(to: NSPoint(x: 614, y: 574))
shackle.lineWidth = 36
shackle.lineCapStyle = .round
nearBlack.setStroke()
shackle.stroke()

// Lock body and keyhole.
roundedRect(
    NSRect(x: 350, y: 520, width: 328, height: 224),
    radius: 46,
    fill: nearBlack
)
terracotta.setFill()
NSBezierPath(ovalIn: NSRect(x: 496, y: 582, width: 36, height: 36)).fill()
NSRect(x: 508, y: 606, width: 12, height: 62).fill()

NSGraphicsContext.restoreGraphicsState()

let outputURL = URL(fileURLWithPath: outputPath)
try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
guard let data = bitmap.representation(using: .png, properties: [:]) else {
    fatalError("Unable to encode icon PNG")
}

try data.write(to: outputURL)
print("Generated \(outputURL.path)")
