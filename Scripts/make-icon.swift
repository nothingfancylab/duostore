// Draws the Duostore app icon and writes the macOS AppIcon set.
//
//     swift Scripts/make-icon.swift App/Assets.xcassets/AppIcon.appiconset
//
// Two overlapping rounded tiles on a dark plate: two stores in one place. Every size is drawn
// directly at its pixel size (not scaled down from the master), and 16 and 32 px use a simpler
// drawing with larger tiles and no shadow or border, so the two tiles still read. The output is
// deterministic: running the script again writes the same bytes.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Prints `message` on standard error and exits with status 1.
func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("make-icon: \(message)\n".utf8))
    exit(1)
}

// MARK: Colours (sRGB)

func rgb(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

let plateTop = rgb(0x1C2026)
let plateBottom = rgb(0x0B0D0F)
let plateBorder = rgb(0x2E343D)
let backTile = rgb(0xF8FAFC, alpha: 0.9)
let limeTop = rgb(0xBEF264)
let lime = rgb(0xA3E635)
let shadow = CGColor(gray: 0, alpha: 0.35)
let tileShadow = CGColor(gray: 0, alpha: 0.45)

guard let sRGB = CGColorSpace(name: CGColorSpace.sRGB) else { fail("no sRGB colour space") }

// MARK: Geometry (a 1024 canvas, CoreGraphics coordinates: origin bottom-left)

let canvas: CGFloat = 1024
let plate = CGRect(x: 100, y: 100, width: 824, height: 824)
let plateRadius: CGFloat = 186

struct Tiles {
    let back: CGRect
    let front: CGRect
    let radius: CGFloat
}

/// The approved drawing.
let fullTiles = Tiles(
    back: CGRect(x: 262, y: 432, width: 360, height: 360),
    front: CGRect(x: 402, y: 232, width: 360, height: 360),
    radius: 84
)

/// 16 and 32 px: larger tiles with the same overlap, so each one is several pixels wide.
let smallTiles = Tiles(
    back: CGRect(x: 214, y: 394, width: 416, height: 416),
    front: CGRect(x: 394, y: 214, width: 416, height: 416),
    radius: 96
)

func rounded(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func fillVertical(_ ctx: CGContext, _ path: CGPath, top: CGColor, bottom: CGColor, in rect: CGRect) {
    guard let gradient = CGGradient(colorsSpace: sRGB, colors: [top, bottom] as CFArray, locations: [0, 1])
    else { fail("cannot make a gradient") }
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    ctx.drawLinearGradient(
        gradient, start: CGPoint(x: rect.midX, y: rect.maxY), end: CGPoint(x: rect.midX, y: rect.minY), options: []
    )
    ctx.restoreGState()
}

/// `scale` is pixels per canvas unit. Shadow offsets and blur are not affected by the context's
/// scale (CoreGraphics applies them in device space), so they are scaled here.
func drawIcon(_ ctx: CGContext, scale: CGFloat, simple: Bool) {
    let platePath = rounded(plate, plateRadius)
    if !simple {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -10 * scale), blur: 28 * scale, color: shadow)
        ctx.addPath(platePath)
        ctx.setFillColor(plateBottom)
        ctx.fillPath()
        ctx.restoreGState()
    }
    fillVertical(ctx, platePath, top: plateTop, bottom: plateBottom, in: plate)
    if !simple {
        ctx.addPath(rounded(plate.insetBy(dx: 3, dy: 3), plateRadius - 3))
        ctx.setStrokeColor(plateBorder)
        ctx.setLineWidth(6)
        ctx.strokePath()
    }

    let tiles = simple ? smallTiles : fullTiles
    ctx.addPath(rounded(tiles.back, tiles.radius))
    ctx.setFillColor(backTile)
    ctx.fillPath()

    let frontPath = rounded(tiles.front, tiles.radius)
    if simple {
        // A plate-coloured gap around the front tile keeps the two shapes apart at 16 px.
        ctx.addPath(rounded(tiles.front.insetBy(dx: -40, dy: -40), tiles.radius + 40))
        ctx.setFillColor(plateBottom)
        ctx.fillPath()
    } else {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: -8 * scale, height: 8 * scale), blur: 30 * scale, color: tileShadow)
        ctx.addPath(frontPath)
        ctx.setFillColor(lime)
        ctx.fillPath()
        ctx.restoreGState()
    }
    fillVertical(ctx, frontPath, top: limeTop, bottom: lime, in: tiles.front)
}

// MARK: Output

func render(pixels: Int) -> CGImage {
    guard let ctx = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
        space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { fail("cannot make a \(pixels) px bitmap context") }
    ctx.interpolationQuality = .high
    ctx.setShouldAntialias(true)
    let scale = CGFloat(pixels) / canvas
    ctx.scaleBy(x: scale, y: scale)
    drawIcon(ctx, scale: scale, simple: pixels <= 32)
    guard let image = ctx.makeImage() else { fail("cannot make the \(pixels) px image") }
    return image
}

func writePNG(_ image: CGImage, to url: URL) {
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { fail("cannot write \(url.path)") }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { fail("cannot write \(url.path)") }
}

/// The macOS AppIcon set: each point size at 1x and 2x.
let entries: [(points: Int, scale: Int)] = [16, 32, 128, 256, 512].flatMap { [($0, 1), ($0, 2)] }

func fileName(points: Int, scale: Int) -> String {
    scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@\(scale)x.png"
}

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: swift Scripts/make-icon.swift <AppIcon.appiconset>\n".utf8))
    exit(64)
}

let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
do {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
} catch {
    fail("cannot create \(directory.path): \(error.localizedDescription)")
}

var rendered: [Int: CGImage] = [:]
var images: [String] = []
for entry in entries {
    let pixels = entry.points * entry.scale
    let image = rendered[pixels] ?? render(pixels: pixels)
    rendered[pixels] = image
    let name = fileName(points: entry.points, scale: entry.scale)
    writePNG(image, to: directory.appendingPathComponent(name))
    images.append("""
        {
          "filename" : "\(name)",
          "idiom" : "mac",
          "scale" : "\(entry.scale)x",
          "size" : "\(entry.points)x\(entry.points)"
        }
    """)
}

let contents = """
{
  "images" : [
\(images.joined(separator: ",\n"))
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}

"""
do {
    try Data(contents.utf8).write(to: directory.appendingPathComponent("Contents.json"))
} catch {
    fail("cannot write Contents.json: \(error.localizedDescription)")
}

print("Wrote \(entries.count) images and Contents.json to \(directory.path)")
