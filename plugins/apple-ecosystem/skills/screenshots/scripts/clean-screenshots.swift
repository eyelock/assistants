import AppKit
import CoreGraphics
import Foundation

// Prepares device screenshots for publication.
//
// A screenshot carries more than the app in it: the status bar has the time,
// the carrier, the battery and the Focus icon; a sheet lets whatever is behind
// it show through; the share sheet offers a row of real contacts. None of that
// belongs in a public repo.
//
// This removes rather than covers. A black box over a name is still a name in
// the file underneath if the box is ever misplaced by a pixel, and once a
// screenshot is committed it is in the history for good. Cropping deletes the
// pixels.
//
// Usage:
//   swift clean-screenshots.swift <input dir> <output dir> [config dir]
//
// The config directory (default: the current directory) may contain any of:
//
//   shots.txt       01-first-run          (published names, in capture order)
//   crops.txt       01-first-run 0.0 0.61 1.0 0.14
//   redactions.txt  01-first-run 0.1 0.4 0.8 0.05
//
// All three are optional, and all take fractions of the original image
// measured from the top-left, so they survive a different device size.

let arguments = CommandLine.arguments
guard arguments.count >= 3 else {
    print("usage: clean-screenshots <input dir> <output dir> [config dir]")
    exit(1)
}

let inputDirectory = URL(fileURLWithPath: arguments[1])
let outputDirectory = URL(fileURLWithPath: arguments[2])
let configDirectory = URL(fileURLWithPath: arguments.count >= 4 ? arguments[3] : ".")
try? FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

/// Fractions of the height. The status bar and the home indicator are fixed
/// furniture on every modern iPhone screenshot, and neither says anything
/// about the app.
let statusBarFraction = 0.055
let homeIndicatorFraction = 0.022

/// Reads a config file of `<filename> <values…>` lines, ignoring comments and
/// blanks. Every config file is optional; a missing one simply means that step
/// does nothing.
func configLines(_ name: String) -> [[String]] {
    let url = configDirectory.appendingPathComponent(name)
    guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
    return
        text
        .components(separatedBy: .newlines)
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty && !$0.hasPrefix("#") }
        .map { $0.split(separator: " ").map(String.init) }
}

/// Fractions of width/height, origin top-left, as they are read off a
/// screenshot.
func rects(_ name: String) -> [(file: String, rect: CGRect)] {
    configLines(name).compactMap { parts in
        guard parts.count == 5, let x = Double(parts[1]), let y = Double(parts[2]),
            let w = Double(parts[3]), let h = Double(parts[4])
        else { return nil }
        return (parts[0], CGRect(x: x, y: y, width: w, height: h))
    }
}

/// A crop replaces the default status-bar trim entirely, for a screenshot
/// where only part of the screen can be published — the share sheet's app row
/// is useful, the row of real contacts above it is not.
///
/// Keyed by **published name**, not by device filename. The published name is
/// the durable thing: `02-share-sheet` is the share sheet forever, while the
/// capture behind it is IMG_1711 today and something else after the next
/// retake. Keying on the filename meant every crop had to be re-pointed
/// whenever the shots were redone, which is precisely when you least want to
/// be re-deciding what is safe to publish.
let crops = Dictionary(rects("crops.txt").map { ($0.file, $0.rect) }, uniquingKeysWith: { _, last in last })
let redactions = rects("redactions.txt")

/// The published names, in the order the screens are captured.
///
/// This is the shot list: the screens the documentation needs. It changes when
/// the app gains or loses a screen, which is rarely — unlike a filename
/// mapping, which changed completely on every retake and so was pure churn.
let shots = configLines("shots.txt").compactMap(\.first)

func load(_ url: URL) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
}

func clean(_ image: CGImage, redactions: [CGRect], crop: CGRect?) -> CGImage? {
    let fullWidth = image.width
    let fullHeight = image.height

    let region: CGRect
    if let crop {
        // No flip: `CGImage.cropping` measures from the top-left, the same way
        // the fractions are read off a screenshot. (`CGContext` below is
        // bottom-left and does need one — the two are not the same space, and
        // assuming they were is what put an earlier crop in the wrong place.)
        region = CGRect(
            x: crop.minX * Double(fullWidth),
            y: crop.minY * Double(fullHeight),
            width: crop.width * Double(fullWidth),
            height: crop.height * Double(fullHeight)
        )
    } else {
        let top = Int(Double(fullHeight) * statusBarFraction)
        let bottom = Int(Double(fullHeight) * homeIndicatorFraction)
        region = CGRect(x: 0, y: top, width: fullWidth, height: fullHeight - top - bottom)
    }

    let width = Int(region.width)
    let height = Int(region.height)
    guard height > 0, width > 0, let cropped = image.cropping(to: region) else { return nil }
    guard !redactions.isEmpty else { return cropped }

    guard
        let context = CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )
    else { return cropped }

    context.draw(cropped, in: CGRect(x: 0, y: 0, width: width, height: height))
    context.setFillColor(CGColor(gray: 0.15, alpha: 1))
    for rect in redactions {
        // Fractions are given top-left; CoreGraphics draws bottom-left.
        let pixels = CGRect(
            x: rect.minX * Double(width),
            y: Double(height) - (rect.minY + rect.height) * Double(height),
            width: rect.width * Double(width),
            height: rect.height * Double(height)
        )
        context.fill(pixels)
    }
    return context.makeImage()
}

let files = (try? FileManager.default.contentsOfDirectory(at: inputDirectory, includingPropertiesForKeys: nil))?
    .filter { ["jpeg", "jpg", "png"].contains($0.pathExtension.lowercased()) }
    .sorted { $0.lastPathComponent < $1.lastPathComponent } ?? []

guard !files.isEmpty else {
    print("no images in \(inputDirectory.path)")
    exit(1)
}

guard !shots.isEmpty else {
    print("shots.txt is empty or missing from \(configDirectory.path)")
    exit(1)
}

// Captures come off a device numbered in the order they were taken, and the
// shot list is in that same order, so position is the mapping.
//
// A mismatch stops the run rather than publishing anything. Off-by-one here
// would rename every image after the missing one — publishing the wrong
// picture under a name the documentation already links to, and applying a
// crop meant for a different screen. That is the failure this tool exists to
// prevent, so it fails closed.
guard files.count == shots.count else {
    print("\(files.count) captures but \(shots.count) shots listed — nothing published.")
    print("")
    print("Expected, in order:")
    for (index, shot) in shots.enumerated() { print(String(format: "  %2d. %@", index + 1, shot)) }
    print("")
    print("Found:")
    for (index, file) in files.enumerated() { print(String(format: "  %2d. %@", index + 1, file.lastPathComponent)) }
    exit(1)
}

for (file, stem) in zip(files, shots) {
    guard let image = load(file) else {
        print("skipped \(file.lastPathComponent): could not decode")
        continue
    }
    let rects = redactions.filter { $0.file == stem }.map(\.rect)
    guard let cleaned = clean(image, redactions: rects, crop: crops[stem]) else {
        print("skipped \(file.lastPathComponent): could not crop")
        continue
    }

    // PNG, not JPEG: these get looked at closely, and re-encoding a JPEG
    // softens text that is already small.
    let destination = outputDirectory.appendingPathComponent(stem + ".png")
    let rep = NSBitmapImageRep(cgImage: cleaned)
    guard let data = rep.representation(using: .png, properties: [:]) else { continue }
    try data.write(to: destination)

    print(
        "\(file.lastPathComponent) → \(destination.lastPathComponent) "
            + "(\(image.width)×\(image.height) → \(cleaned.width)×\(cleaned.height)"
            + (rects.isEmpty ? "" : ", \(rects.count) redaction(s)") + ")")
}
