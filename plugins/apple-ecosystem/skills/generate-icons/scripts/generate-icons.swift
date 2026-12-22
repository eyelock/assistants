import AppKit
import CoreGraphics
import Foundation

// swiftlint:disable force_try
//
// A build-time tool, run by hand or by `make icons`. If it can't write the
// icon there is nothing sensible to recover to, and stopping with the actual
// error is more useful than a diagnostic wrapped around it.

// Draws the app icon marks. Code rather than an image generator so the
// geometry is exact, the colours are the real brand values, every size is
// resharpened rather than resampled, and a tweak is a one-line edit.
//
// App icon rules this obeys: square, full bleed, opaque (no alpha channel —
// a transparent app icon is rejected), no text, and no rounded-rect border of
// its own, because iOS applies its own mask on top.

// Usage:
//   swift generate-icons.swift <appiconset dir> <assets dir> <action appiconset dir> [preview dir]
//
// Writes the 1024 app icon and its Contents.json into the first directory, the
// pass/document assets into the second, the action extension's template icon
// into the third, and — given a fourth — a contact sheet of the design options
// for comparison at real size.
guard CommandLine.arguments.count >= 4 else {
    print("usage: generate-icons <appiconset dir> <assets dir> <action appiconset dir> [preview dir]")
    exit(1)
}
let appIconSet = URL(fileURLWithPath: CommandLine.arguments[1])
let passAssets = URL(fileURLWithPath: CommandLine.arguments[2])
let actionIconSet = URL(fileURLWithPath: CommandLine.arguments[3])
let previewDirectory = CommandLine.arguments.count > 4 ? URL(fileURLWithPath: CommandLine.arguments[4]) : nil

let navyTop = CGColor(srgbRed: 0.106, green: 0.239, blue: 0.451, alpha: 1)
let navyBottom = CGColor(srgbRed: 0.043, green: 0.102, blue: 0.227, alpha: 1)
let white = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)

enum Variant: String, CaseIterable {
    case wallet, ticket, code
}

func makeContext(_ pixels: Int) -> CGContext {
    CGContext(
        data: nil,
        width: pixels,
        height: pixels,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        // noneSkipLast: opaque, no alpha channel, exactly what the App Store wants.
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    )!
}

func plusPath(center: CGPoint, arm: CGFloat, thickness: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let radius = thickness / 2
    path.addRoundedRect(
        in: CGRect(x: center.x - arm, y: center.y - thickness / 2, width: arm * 2, height: thickness),
        cornerWidth: radius, cornerHeight: radius
    )
    path.addRoundedRect(
        in: CGRect(x: center.x - thickness / 2, y: center.y - arm, width: thickness, height: arm * 2),
        cornerWidth: radius, cornerHeight: radius
    )
    return path
}

/// The chosen mark: a ticket stub. More specific to what this app does than a
/// wallet, which reads as a finance app, and the notches and tear line still
/// read at the ~120px an icon is actually seen at.
///
/// Everything is proportional to the ticket body, so the same drawing serves
/// the 1024px app icon and a 29px pass icon.
///
/// `knockout` nil means punch the details straight through to transparency —
/// what the pass logo needs, since it sits on the pass's own background.
func drawTicket(in context: CGContext, frame: CGRect, glyph: CGColor, knockout: CGColor?) {
    let height = frame.height

    context.setFillColor(glyph)
    context.addPath(
        CGPath(
            roundedRect: frame,
            cornerWidth: height * 0.155, cornerHeight: height * 0.155,
            transform: nil
        ))
    context.fillPath()

    if let knockout {
        context.setFillColor(knockout)
        context.setStrokeColor(knockout)
    } else {
        context.setBlendMode(.clear)
    }

    // Perforation notches, straddling the left and right edges.
    let notch = height * 0.167
    for x in [frame.minX, frame.maxX] {
        context.addEllipse(in: CGRect(x: x - notch, y: frame.midY - notch, width: notch * 2, height: notch * 2))
    }
    context.fillPath()

    let tearX = frame.minX + frame.width * 0.707
    context.setLineWidth(height * 0.043)
    context.setLineCap(.round)
    context.setLineDash(phase: 0, lengths: [height * 0.067, height * 0.076])
    context.move(to: CGPoint(x: tearX, y: frame.minY + height * 0.131))
    context.addLine(to: CGPoint(x: tearX, y: frame.maxY - height * 0.131))
    context.strokePath()
    context.setLineDash(phase: 0, lengths: [])

    context.addPath(
        plusPath(
            center: CGPoint(x: frame.minX + frame.width * 0.35, y: frame.midY),
            arm: height * 0.226,
            thickness: height * 0.124
        ))
    context.fillPath()

    context.setBlendMode(.normal)
}

func ticketFrame(in s: CGFloat) -> CGRect {
    CGRect(x: 0.15 * s, y: 0.29 * s, width: 0.70 * s, height: 0.42 * s)
}

func draw(_ variant: Variant, in context: CGContext, size s: CGFloat) {
    let gradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [navyTop, navyBottom] as CFArray,
        locations: [0, 1]
    )!
    context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: s), end: CGPoint(x: 0, y: 0), options: [])

    context.setFillColor(white)

    switch variant {
    case .wallet:
        // Wallet body, with the flap implied by a notch of background rather
        // than an outline — outlines disappear first when an icon is scaled down.
        let body = CGRect(x: 0.20 * s, y: 0.27 * s, width: 0.60 * s, height: 0.42 * s)
        context.addPath(CGPath(roundedRect: body, cornerWidth: 0.075 * s, cornerHeight: 0.075 * s, transform: nil))
        context.fillPath()

        let flap = CGRect(x: 0.245 * s, y: 0.63 * s, width: 0.51 * s, height: 0.10 * s)
        context.addPath(CGPath(roundedRect: flap, cornerWidth: 0.05 * s, cornerHeight: 0.05 * s, transform: nil))
        context.fillPath()

        // Clasp: knocked out of the body in background navy, so it reads as
        // depth without needing a second colour.
        context.setBlendMode(.copy)
        context.setFillColor(navyBottom)
        let clasp = CGRect(x: 0.645 * s, y: 0.40 * s, width: 0.175 * s, height: 0.135 * s)
        context.addPath(CGPath(roundedRect: clasp, cornerWidth: 0.0525 * s, cornerHeight: 0.0525 * s, transform: nil))
        context.fillPath()
        context.setBlendMode(.normal)

        context.setFillColor(navyBottom)
        context.addPath(plusPath(center: CGPoint(x: 0.415 * s, y: 0.475 * s), arm: 0.105 * s, thickness: 0.058 * s))
        context.fillPath()

    case .ticket:
        drawTicket(in: context, frame: ticketFrame(in: s), glyph: white, knockout: navyBottom)

    case .code:
        // The QR finder pattern — the single most recognisable thing about
        // what gets shared into this app.
        let body = CGRect(x: 0.17 * s, y: 0.17 * s, width: 0.66 * s, height: 0.66 * s)
        context.addPath(CGPath(roundedRect: body, cornerWidth: 0.09 * s, cornerHeight: 0.09 * s, transform: nil))
        context.fillPath()

        let finder = 0.19 * s
        let inset = 0.235 * s
        let positions = [
            CGPoint(x: inset, y: s - inset - finder),
            CGPoint(x: s - inset - finder, y: s - inset - finder),
            CGPoint(x: inset, y: inset),
        ]
        for origin in positions {
            context.setFillColor(navyBottom)
            context.addPath(
                CGPath(
                    roundedRect: CGRect(origin: origin, size: CGSize(width: finder, height: finder)),
                    cornerWidth: 0.035 * s, cornerHeight: 0.035 * s, transform: nil
                ))
            context.fillPath()

            context.setFillColor(white)
            let ring = finder * 0.24
            context.addPath(
                CGPath(
                    roundedRect: CGRect(x: origin.x + ring, y: origin.y + ring, width: finder - ring * 2, height: finder - ring * 2),
                    cornerWidth: 0.018 * s, cornerHeight: 0.018 * s, transform: nil
                ))
            context.fillPath()

            context.setFillColor(navyBottom)
            let core = finder * 0.44
            context.addPath(
                CGPath(
                    roundedRect: CGRect(x: origin.x + (finder - core) / 2, y: origin.y + (finder - core) / 2, width: core, height: core),
                    cornerWidth: 0.012 * s, cornerHeight: 0.012 * s, transform: nil
                ))
            context.fillPath()
        }

        context.setFillColor(navyBottom)
        context.addPath(plusPath(center: CGPoint(x: s - inset - finder / 2, y: inset + finder / 2), arm: 0.105 * s, thickness: 0.055 * s))
        context.fillPath()
    }
}

func render(_ variant: Variant, pixels: Int) -> CGImage {
    let context = makeContext(pixels)
    draw(variant, in: context, size: CGFloat(pixels))
    return context.makeImage()!
}

func write(_ image: CGImage, to url: URL) {
    let rep = NSBitmapImageRep(cgImage: image)
    try! rep.representation(using: .png, properties: [:])!.write(to: url)
}

func writeFile(_ text: String, to url: URL) {
    try! text.write(to: url, atomically: true, encoding: .utf8)
}

// ---- App icon: opaque, square, full bleed, no text, and no rounded-rect
// border of its own, because iOS masks it itself. ----

try! FileManager.default.createDirectory(at: appIconSet, withIntermediateDirectories: true)

write(render(.ticket, pixels: 1024), to: appIconSet.appendingPathComponent("AppIcon-1024.png"))
writeFile(
    """
    {
      "images" : [
        {
          "filename" : "AppIcon-1024.png",
          "idiom" : "universal",
          "platform" : "ios",
          "size" : "1024x1024"
        }
      ],
      "info" : { "author" : "xcode", "version" : 1 }
    }
    """, to: appIconSet.appendingPathComponent("Contents.json"))

// The catalogue's own Contents.json, one level up from the icon set.
writeFile(
    """
    {
      "info" : { "author" : "xcode", "version" : 1 }
    }
    """, to: appIconSet.deletingLastPathComponent().appendingPathComponent("Contents.json"))
print("wrote \(appIconSet.path)")

// ---- Action extension icon. ----
//
// An action extension does **not** inherit its containing app's icon the way
// a share extension does. With no icon of its own it draws as a broken
// placeholder in the share sheet's action list — which is exactly what
// happened when this extension was converted from one kind to the other.
//
// It is also used as a *template*: iOS takes the alpha channel as a mask and
// paints its own colour through it, so the colours here are irrelevant and
// only the shape matters. Hence black on transparent, with the ticket detail
// punched through — the same `knockout: nil` path the pass logo uses.
//
// Drawn larger in frame than the app icon: at 60pt in a list of system
// glyphs, the app icon's generous margins read as a small, timid mark.

func makeAlphaContext(_ pixels: Int) -> CGContext {
    CGContext(
        data: nil,
        width: pixels,
        height: pixels,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
}

func renderActionTemplate(pixels: Int) -> CGImage {
    let context = makeAlphaContext(pixels)
    let s = CGFloat(pixels)
    context.clear(CGRect(x: 0, y: 0, width: s, height: s))

    let black = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
    let width = 0.88 * s
    let height = width * 0.6
    let frame = CGRect(x: (s - width) / 2, y: (s - height) / 2, width: width, height: height)

    drawTicket(in: context, frame: frame, glyph: black, knockout: nil)
    return context.makeImage()!
}

try! FileManager.default.createDirectory(at: actionIconSet, withIntermediateDirectories: true)

// The 60pt iPhone slots are the ones an action extension reads.
for scale in [2, 3] {
    write(
        renderActionTemplate(pixels: 60 * scale),
        to: actionIconSet.appendingPathComponent("Icon-60@\(scale)x.png"))
}
writeFile(
    """
    {
      "images" : [
        {
          "filename" : "Icon-60@2x.png",
          "idiom" : "iphone",
          "scale" : "2x",
          "size" : "60x60"
        },
        {
          "filename" : "Icon-60@3x.png",
          "idiom" : "iphone",
          "scale" : "3x",
          "size" : "60x60"
        }
      ],
      "info" : { "author" : "xcode", "version" : 1 }
    }
    """, to: actionIconSet.appendingPathComponent("Contents.json"))
writeFile(
    """
    {
      "info" : { "author" : "xcode", "version" : 1 }
    }
    """, to: actionIconSet.deletingLastPathComponent().appendingPathComponent("Contents.json"))
print("wrote \(actionIconSet.path)")

// ---- Pass assets. The icon is what Wallet shows in the pass list and on the
// lock screen, so it keeps its own background. The logo sits on the pass's
// background colour, so it is drawn white with the detail punched through to
// transparency — this is where an alpha channel genuinely matters, and where
// the JPEG that started all this would have been useless. ----

try! FileManager.default.createDirectory(at: passAssets, withIntermediateDirectories: true)

for (name, pixels) in [("icon.png", 29), ("icon@2x.png", 58), ("icon@3x.png", 87)] {
    write(render(.ticket, pixels: pixels), to: passAssets.appendingPathComponent(name))
}

for (name, scale) in [("logo.png", 1), ("logo@2x.png", 2), ("logo@3x.png", 3)] {
    let width = 160 * scale
    let height = 50 * scale
    let context = CGContext(
        data: nil, width: width, height: height,
        bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    let bodyHeight = CGFloat(height) * 0.76
    let bodyWidth = bodyHeight * (0.70 / 0.42)
    drawTicket(
        in: context,
        // Left-aligned: a pass logo sits in the pass's top-left corner.
        frame: CGRect(
            x: CGFloat(height) * 0.22,
            y: (CGFloat(height) - bodyHeight) / 2,
            width: bodyWidth,
            height: bodyHeight
        ),
        glyph: white,
        knockout: nil
    )
    write(context.makeImage()!, to: passAssets.appendingPathComponent(name))
}
print("wrote \(passAssets.path)")

guard let previewDirectory else { exit(0) }
let outputDirectory = previewDirectory

for variant in Variant.allCases {
    let url = outputDirectory.appendingPathComponent("icon-\(variant.rawValue)-1024.png")
    write(render(variant, pixels: 1024), to: url)
    print("wrote \(url.path)")
}

// ---- Contact sheet: each mark large, and again at the size it will really
// be on a home screen, both under the iOS squircle mask. An icon that only
// works at 1024 is an icon that doesn't work. ----

let large = 300
let actual = 120
let gap = 40
let sheetWidth = Variant.allCases.count * large + (Variant.allCases.count + 1) * gap
let sheetHeight = large + actual + gap * 3

let sheet = CGContext(
    data: nil, width: sheetWidth, height: sheetHeight,
    bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpaceCreateDeviceRGB(),
    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
)!
sheet.setFillColor(CGColor(srgbRed: 0.93, green: 0.93, blue: 0.95, alpha: 1))
sheet.fill(CGRect(x: 0, y: 0, width: sheetWidth, height: sheetHeight))

func maskedDraw(_ image: CGImage, in context: CGContext, at rect: CGRect) {
    context.saveGState()
    // iOS rounds app icons at about 22.37% of the icon's width.
    context.addPath(
        CGPath(
            roundedRect: rect,
            cornerWidth: rect.width * 0.2237,
            cornerHeight: rect.width * 0.2237,
            transform: nil
        ))
    context.clip()
    context.draw(image, in: rect)
    context.restoreGState()
}

for (index, variant) in Variant.allCases.enumerated() {
    let image = render(variant, pixels: 1024)
    let x = CGFloat(gap + index * (large + gap))
    maskedDraw(image, in: sheet, at: CGRect(x: x, y: CGFloat(gap * 2 + actual), width: CGFloat(large), height: CGFloat(large)))
    maskedDraw(
        image, in: sheet, at: CGRect(x: x + CGFloat(large - actual) / 2, y: CGFloat(gap), width: CGFloat(actual), height: CGFloat(actual)))
}

let sheetURL = outputDirectory.appendingPathComponent("icon-options.png")
write(sheet.makeImage()!, to: sheetURL)
print("wrote \(sheetURL.path)")
