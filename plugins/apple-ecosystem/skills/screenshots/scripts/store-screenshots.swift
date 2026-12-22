#!/usr/bin/env swift

// Build App Store screenshots from the published documentation ones.
//
// App Store Connect accepts a short list of exact pixel sizes and refuses
// anything else. A device capture is not one of them — an iPhone 16 Pro
// screenshot is 1206x2622, which is not an upload size, so the obvious move
// of dragging a screenshot straight in fails with a message about dimensions
// and no hint that scaling is what is wanted.
//
// The source is deliberately docs/screenshots rather than the raw captures.
// Those are already cropped and redacted for a public website, so nothing can
// reach the App Store that is not already published. Sourcing from raw would
// make every listing a fresh chance to publish somebody's contacts.
//
// Images are scaled to fit and centred rather than cropped to fill: the
// published shots have different heights, because some of them are cropped,
// and cropping to fill would silently cut content out of exactly the ones
// that were cropped for a reason.

import AppKit
import CoreGraphics
import Foundation

// 6.5" display. Also accepted at 1242x2688; this is the taller of the two and
// the one App Store Connect lists first.
let canvas = CGSize(width: 1284, height: 2778)

// Behind the letterboxing. The documentation theme colour, so a padded shot
// reads as deliberate rather than as a mistake.
let background = CGColor(red: 0x1b / 255.0, green: 0x3d / 255.0, blue: 0x73 / 255.0, alpha: 1)

let arguments = CommandLine.arguments
guard arguments.count >= 4 else {
    print("usage: store-screenshots.swift <published-dir> <out-dir> <list-file>")
    exit(2)
}
let sourceDirectory = URL(fileURLWithPath: arguments[1])
let outputDirectory = URL(fileURLWithPath: arguments[2])
let listFile = URL(fileURLWithPath: arguments[3])

func names(in file: URL) -> [String] {
    guard let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
    return text.split(separator: "\n")
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty && !$0.hasPrefix("#") }
}

let wanted = names(in: listFile)
guard !wanted.isEmpty else {
    print("no screens listed in \(listFile.path); nothing to build")
    exit(1)
}

// Apple shows the first three on the installation sheet, and ten is the cap.
guard wanted.count <= 10 else {
    print("\(wanted.count) screens listed; App Store Connect accepts at most 10")
    exit(1)
}

try? FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

var built = 0
for (index, name) in wanted.enumerated() {
    let source = sourceDirectory.appendingPathComponent("\(name).png")
    guard
        let data = try? Data(contentsOf: source),
        let image = NSImage(data: data),
        let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
    else {
        print("missing or unreadable: \(source.path)")
        exit(1)
    }

    guard
        let context = CGContext(
            data: nil,
            width: Int(canvas.width),
            height: Int(canvas.height),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            // No alpha. Apple rejects screenshots with an alpha channel, and
            // the failure arrives by email long after the upload looked fine.
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )
    else {
        print("could not create a drawing context")
        exit(1)
    }

    context.setFillColor(background)
    context.fill(CGRect(origin: .zero, size: canvas))

    let scale = min(canvas.width / CGFloat(cgImage.width), canvas.height / CGFloat(cgImage.height))
    let size = CGSize(width: CGFloat(cgImage.width) * scale, height: CGFloat(cgImage.height) * scale)
    let origin = CGPoint(x: (canvas.width - size.width) / 2, y: (canvas.height - size.height) / 2)
    context.interpolationQuality = .high
    context.draw(cgImage, in: CGRect(origin: origin, size: size))

    guard let output = context.makeImage() else {
        print("could not render \(name)")
        exit(1)
    }

    // Numbered by position, because App Store Connect orders screenshots by
    // filename and the order is the story the listing tells.
    let destination = outputDirectory.appendingPathComponent(String(format: "%02d-%@.png", index + 1, name))
    guard
        let sink = CGImageDestinationCreateWithURL(destination as CFURL, "public.png" as CFString, 1, nil)
    else {
        print("could not write \(destination.path)")
        exit(1)
    }
    CGImageDestinationAddImage(sink, output, nil)
    guard CGImageDestinationFinalize(sink) else {
        print("could not finalise \(destination.path)")
        exit(1)
    }

    print("\(name) (\(cgImage.width)x\(cgImage.height)) → \(destination.lastPathComponent) (\(Int(canvas.width))x\(Int(canvas.height)))")
    built += 1
}

print("")
print("\(built) screenshot(s) in \(outputDirectory.path)")
print("Upload to App Store Connect under iPhone 6.5\" Display.")
