import AppKit
import CoreGraphics
import CoreImage
import Foundation
import PDFKit

// Builds the test fixtures: a two-page ticket PDF with a real text layer, and
// a "screenshot" of it complete with mail-app chrome.
//
// These are synthetic on purpose. The originals were a real booking — real
// name, home address, and live scannable admission barcodes — which has no
// business sitting in a repo. This reproduces the shape of that document,
// including the parts that actually caught bugs:
//
//  * the same reference code appearing in the page header as well as under
//    its own heading (which fooled label detection into using the header)
//  * two different codes on one ticket, one inline after its label, one under
//    a heading
//  * the event line carrying both the name and the date, with a separate
//    transaction date elsewhere to be distinguished from
//  * a venue visible only truncated in the screenshot's nav bar, so the
//    "don't hallucinate the rest of the name" behaviour stays covered

let outputDirectory = URL(fileURLWithPath: CommandLine.arguments[1])

/// Draws its own codes rather than taking them as files.
///
/// They used to be arguments, which meant regenerating a fixture required
/// finding or remaking two PNGs first — a step nobody remembers, and enough
/// friction that the fixtures effectively could not be rebuilt. A fixture you
/// cannot regenerate is a binary blob with a story attached.
func qrCode(_ value: String) -> NSImage {
    let filter = CIFilter(name: "CIQRCodeGenerator")!
    filter.setValue(value.data(using: .ascii), forKey: "inputMessage")
    // High correction, because these get photographed, scaled and re-encoded
    // on the way through a test.
    filter.setValue("H", forKey: "inputCorrectionLevel")
    let scaled = filter.outputImage!.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
    let representation = NSCIImageRep(ciImage: scaled)
    let image = NSImage(size: representation.size)
    image.addRepresentation(representation)
    return image
}

let transactionQR = qrCode("DAL-COL-TEST01-X")
let bookingQR = qrCode("DAL-CBK-TEST02-Y")

let transactionCode = "DAL-COL-TEST01-X"
let bookingCode = "DAL-CBK-TEST02-Y"

let pageSize = CGSize(width: 595, height: 842)  // A4 points

func draw(_ text: String, at point: CGPoint, size: CGFloat = 9, bold: Bool = false) {
    let font = bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size)
    (text as NSString).draw(at: point, withAttributes: [.font: font, .foregroundColor: NSColor.black])
}

func draw(_ image: NSImage, at rect: CGRect) {
    image.draw(in: rect)
}

let pdfURL = outputDirectory.appendingPathComponent("SampleTicket.pdf")
var mediaBox = CGRect(origin: .zero, size: pageSize)
let context = CGContext(pdfURL as CFURL, mediaBox: &mediaBox, nil)!
let graphicsContext = NSGraphicsContext(cgContext: context, flipped: false)

// ---- Page 1 ----
context.beginPDFPage(nil)
NSGraphicsContext.current = graphicsContext

// Header repeats the transaction code — the case that broke label detection.
draw("Example Mail - Dalkeith Country Park Order Details - \(transactionCode)", at: CGPoint(x: 40, y: 800), size: 7)
draw("18/09/2026, 16:36", at: CGPoint(x: 460, y: 800), size: 7)

draw("Sample Person <sample.person@example.com>", at: CGPoint(x: 40, y: 760), size: 9, bold: true)
draw("Dalkeith Country Park Order Details - \(transactionCode)", at: CGPoint(x: 40, y: 740), size: 11, bold: true)
draw("1 message", at: CGPoint(x: 40, y: 725), size: 8)
draw("Dalkeith Country Park <tickets@example.com> To: sample.person@example.com", at: CGPoint(x: 40, y: 705), size: 8)
draw("Wed, Sep 16, 2026 at 7:48 AM", at: CGPoint(x: 380, y: 685), size: 8)

draw("Transaction Reference", at: CGPoint(x: 40, y: 600), size: 9)
draw(transactionCode, at: CGPoint(x: 250, y: 575), size: 11)
draw(transactionQR, at: CGRect(x: 250, y: 470, width: 95, height: 95))

draw("Order Details", at: CGPoint(x: 40, y: 430), size: 9, bold: true)
draw("Customer Details", at: CGPoint(x: 380, y: 430), size: 9, bold: true)
draw("Description        Qty   Price   Total", at: CGPoint(x: 40, y: 415), size: 8)
draw("DAL-CCU-TEST03-Z", at: CGPoint(x: 380, y: 415), size: 8)
draw("VIP                      2     £20.00  £40.00", at: CGPoint(x: 40, y: 400), size: 8)
draw("Sample Person", at: CGPoint(x: 380, y: 400), size: 8)
draw("Total                                       £40", at: CGPoint(x: 40, y: 385), size: 8)
draw("1 Example Street", at: CGPoint(x: 380, y: 385), size: 8)
draw("Edinburgh", at: CGPoint(x: 380, y: 370), size: 8)
draw("EH1 1AA", at: CGPoint(x: 380, y: 355), size: 8)

// A second, earlier date the event date must not be confused with.
draw("Transaction Date: 16 September 2026 07:48", at: CGPoint(x: 150, y: 335), size: 8, bold: true)
draw("Note: Restrictions to opening dates or times may apply.", at: CGPoint(x: 40, y: 310), size: 8)

draw("Description", at: CGPoint(x: 40, y: 280), size: 8, bold: true)
draw("Qty   Price", at: CGPoint(x: 460, y: 280), size: 8, bold: true)
draw("VIP", at: CGPoint(x: 40, y: 265), size: 8)
draw("2     £40.00", at: CGPoint(x: 460, y: 265), size: 8)

draw("Booking Details", at: CGPoint(x: 40, y: 235), size: 9, bold: true)
// Label and code on one line — the other shape label detection must handle.
draw("Booking Reference:\(bookingCode)", at: CGPoint(x: 150, y: 215), size: 8, bold: true)

context.endPDFPage()

// ---- Page 2 ----
context.beginPDFPage(nil)
NSGraphicsContext.current = graphicsContext

draw("Example Mail - Dalkeith Country Park Order Details - \(transactionCode)", at: CGPoint(x: 40, y: 800), size: 7)
draw("18/09/2026, 16:36", at: CGPoint(x: 460, y: 800), size: 7)

// The booking QR lands at the top of page 2, split from its label on page 1.
draw(bookingQR, at: CGRect(x: 250, y: 660, width: 95, height: 95))

draw("Scream (18+) VIP on 31 October 2026 20:00 (duration: 120 mins)", at: CGPoint(x: 40, y: 630), size: 9)
draw("Items", at: CGPoint(x: 40, y: 612), size: 8, bold: true)
draw("Participants", at: CGPoint(x: 300, y: 612), size: 8, bold: true)
draw("Description", at: CGPoint(x: 40, y: 597), size: 8)
draw("Qty   Price", at: CGPoint(x: 300, y: 597), size: 8)
draw("VIP", at: CGPoint(x: 40, y: 580), size: 8)
draw("2     £40.00", at: CGPoint(x: 300, y: 580), size: 8)
draw("Sample Person", at: CGPoint(x: 40, y: 560), size: 8)
draw("Unnamed Participant", at: CGPoint(x: 40, y: 545), size: 8)

draw("Ticket Footer", at: CGPoint(x: 40, y: 515), size: 8)
draw("For Office Use", at: CGPoint(x: 250, y: 495), size: 8, bold: true)

// Transaction code appears twice more, keeping its "seen 3x" majority.
draw(transactionCode, at: CGPoint(x: 40, y: 420), size: 10)
draw(transactionQR, at: CGRect(x: 430, y: 395, width: 85, height: 85))
draw(transactionQR, at: CGRect(x: 55, y: 250, width: 80, height: 80))
draw("noname", at: CGPoint(x: 150, y: 300), size: 8, bold: true)

context.endPDFPage()
context.closePDF()
NSGraphicsContext.current = nil

print("wrote \(pdfURL.path)")

// ---- Screenshot: both pages stacked, as a mail app shows one continuous
// document, so the screenshot carries both codes like the original did ----
let document = PDFDocument(url: pdfURL)!
let scale: CGFloat = 2.0
let shotSize = CGSize(width: pageSize.width * scale, height: pageSize.height * scale * 2)

let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(shotSize.width),
    pixelsHigh: Int(shotSize.height),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
let cg = NSGraphicsContext.current!.cgContext

cg.setFillColor(NSColor.white.cgColor)
cg.fill(CGRect(origin: .zero, size: shotSize))
for index in 0..<document.pageCount {
    guard let page = document.page(at: index) else { continue }
    cg.saveGState()
    // Page 0 on top, page 1 below it.
    cg.translateBy(x: 0, y: CGFloat(document.pageCount - 1 - index) * pageSize.height * scale)
    cg.scaleBy(x: scale, y: scale)
    page.draw(with: .mediaBox, to: cg)
    cg.restoreGState()
}

// Nav bar, with the venue truncated exactly as a phone would show it — this
// is what keeps the "don't invent the rest of the name" case covered.
cg.setFillColor(NSColor(white: 0.85, alpha: 1).cgColor)
cg.fill(CGRect(x: 0, y: shotSize.height - 90, width: shotSize.width, height: 90))
NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: false)
draw("Dalkeith Cou...", at: CGPoint(x: shotSize.width / 2 - 60, y: shotSize.height - 55), size: 20, bold: true)
draw("23:18", at: CGPoint(x: 40, y: shotSize.height - 55), size: 16, bold: true)

let shotURL = outputDirectory.appendingPathComponent("SampleTicketScreenshot.jpeg")
let jpeg = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.9])!
try jpeg.write(to: shotURL)
NSGraphicsContext.current = nil
print("wrote \(shotURL.path)")

// ---- A second ticket, deliberately unlike the first. ----
//
// Every extraction test ran against one document, which means the rules could
// have been fitted to that document and nothing would have said so. This one
// differs in the ways that matter:
//
//  * one code instead of two, so the flow goes straight to review
//  * a different label ("Admission Reference") for the code
//  * a "Booked:" line near the top, which is a transaction date wearing a
//    different word than the first fixture's "Transaction Date:"
//  * the event, venue and address on three consecutive lines rather than
//    spread across two pages
//  * a real, findable venue, so the map lookup has something to return
//
// If a change makes extraction pass on one of these and fail on the other,
// that is the signal this fixture exists to give.

let singleCode = "GSC-ADM-TEST07-K"
let singlePage = CGSize(width: 595, height: 842)

let secondData = NSMutableData()
var secondBox = CGRect(origin: .zero, size: singlePage)
let secondContext = CGContext(consumer: CGDataConsumer(data: secondData)!, mediaBox: &secondBox, nil)!

func line(_ string: String, x: CGFloat, y: CGFloat, size: CGFloat = 9, bold: Bool = false) {
    let font = bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size)
    let text = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: NSColor.black])
    NSGraphicsContext.current = NSGraphicsContext(cgContext: secondContext, flipped: false)
    text.draw(at: CGPoint(x: x, y: y))
}

secondContext.beginPDFPage(nil)
secondContext.setFillColor(NSColor.white.cgColor)
secondContext.fill(secondBox)

line("Example Mail — Glasgow Science Centre booking confirmation", x: 40, y: 800, size: 7)
line("Your tickets", x: 40, y: 755, size: 16, bold: true)
line("Glasgow Science Centre <tickets@example.com>  To: sample.person@example.com", x: 40, y: 730, size: 8)
line("Booked: 2 September 2026 11:04", x: 40, y: 712, size: 8)

line("Planetarium: The Night Sky Live on 14 November 2026 19:30 (duration: 60 mins)", x: 40, y: 660, size: 10, bold: true)
line("Glasgow Science Centre", x: 40, y: 640)
line("50 Pacific Quay, Glasgow, G51 1EA", x: 40, y: 624, size: 8)

line("Admission", x: 40, y: 585, bold: true)
line("Description            Qty     Price", x: 40, y: 566, size: 8)
line("Adult                   2     £18.00", x: 40, y: 550, size: 8)
line("Total                        £36.00", x: 40, y: 534, size: 8)

line("Admission Reference", x: 40, y: 480, bold: true)
if let code = qrCode(singleCode).cgImage(forProposedRect: nil, context: nil, hints: nil) {
    secondContext.draw(code, in: CGRect(x: 40, y: 300, width: 160, height: 160))
}
line(singleCode, x: 40, y: 285)
line("Please have this code ready at the door.", x: 40, y: 250, size: 8)

secondContext.endPDFPage()
secondContext.closePDF()

let secondURL = outputDirectory.appendingPathComponent("SingleCodeTicket.pdf")
try! secondData.write(to: secondURL)
print("wrote \(secondURL.path)")

// ---- A third ticket: billed by a promoter. ----
//
// Concert tickets usually open with the promoter's billing — "SOMEBODY
// PRESENTS" — above the act, with the venue on a line of its own below. A
// real one was imported with the promoter as the venue and the venue under
// Section, because the model was asked for "the organisation hosting the
// event", which a promoter's billing line is. This reproduces that shape:
//
//  * the promoter's billing on the first line, in capitals, like the venue,
//    and saying CONCERTS — which reads as an organiser of events
//  * a venue whose name has no "hall", "arena" or "park" in it to give it
//    away. A first version said HALL, and the old wording got that right
//    every time: the fixture did not reproduce the bug until this changed
//  * the act, an age restriction, then the venue and its street address —
//    no labels on any of them
//  * general admission, so there is no seat and Section must stay empty
//  * labels and values in separate columns, including "TICKET SECTION:"
//    whose value is the admission type
//
// Venue and promoter are both invented; the act and code are marked TEST.

let promoterCode = "EXP-GA-TEST11-P"
let promoterData = NSMutableData()
var promoterBox = CGRect(origin: .zero, size: singlePage)
let promoterContext = CGContext(consumer: CGDataConsumer(data: promoterData)!, mediaBox: &promoterBox, nil)!

func promoterLine(_ string: String, x: CGFloat, y: CGFloat, size: CGFloat = 10, bold: Bool = false) {
    let font = bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size)
    let text = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: NSColor.black])
    NSGraphicsContext.current = NSGraphicsContext(cgContext: promoterContext, flipped: false)
    text.draw(at: CGPoint(x: x, y: y))
}

promoterContext.beginPDFPage(nil)
promoterContext.setFillColor(NSColor.white.cgColor)
promoterContext.fill(promoterBox)

promoterLine("EXAMPLE CONCERTS PRESENTS", x: 40, y: 790, size: 12, bold: true)
promoterLine("THE TEST QUARTET", x: 40, y: 735, size: 18, bold: true)
promoterLine("14+ (UNDER 16S WITH AN ADULT)", x: 40, y: 715, size: 9)
promoterLine("FOUNDRY TESTWORKS", x: 40, y: 695, size: 12, bold: true)
promoterLine("1 Example Yard, Testtown TE1 1ST", x: 40, y: 680, size: 9)
promoterLine("Saturday 14 November 2026 at 19:00", x: 110, y: 600, size: 10)
// Labels in one column, values in another. Text extraction takes them apart,
// so "TICKET SECTION:" and its value arrive separated — and the value is the
// admission type, which is how the admission type reached Section.
promoterLine("TICKET SECTION:", x: 200, y: 580, size: 8)
promoterLine("GENERAL ADMISSION", x: 330, y: 579, size: 9)
promoterLine("TICKET TYPE:", x: 205, y: 560, size: 8)
promoterLine("FACE VALUE:", x: 285, y: 560, size: 8)
promoterLine("GENERAL ADMISSION", x: 165, y: 540, size: 9)
promoterLine("£25.00", x: 215, y: 540, size: 9)
promoterLine("CONFIRMATION No:", x: 270, y: 520, size: 8)
promoterLine("NAME:", x: 330, y: 518, size: 8)
promoterLine("TESTCONF11", x: 310, y: 470, size: 9)
promoterLine("Sample Person", x: 340, y: 470, size: 9)
if let code = qrCode(promoterCode).cgImage(forProposedRect: nil, context: nil, hints: nil) {
    promoterContext.draw(code, in: CGRect(x: 420, y: 300, width: 140, height: 140))
}
promoterLine(promoterCode, x: 430, y: 285, size: 9)
promoterLine("Venue and/or event organiser T&Cs may also apply.", x: 40, y: 250, size: 7)

promoterContext.endPDFPage()
promoterContext.closePDF()

let promoterURL = outputDirectory.appendingPathComponent("PromoterBilledTicket.pdf")
try! promoterData.write(to: promoterURL)
print("wrote \(promoterURL.path)")
