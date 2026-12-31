import Cocoa
import PDFKit
import XCTest
@testable import comicReader

class RunnerTests: XCTestCase {
  func testPageRecognitionOnTallComic() throws {
    let image = NSImage(size: NSSize(width: 800, height: 3400))
    image.lockFocus()
    NSColor.white.setFill()
    NSRect(origin: .zero, size: image.size).fill()
    let style: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: 52), .foregroundColor: NSColor.black,
    ]
    ("明天见" as NSString).draw(at: NSPoint(x: 60, y: 2980), withAttributes: style)
    ("See you tomorrow" as NSString).draw(at: NSPoint(x: 60, y: 400), withAttributes: style)
    image.unlockFocus()

    let data = try XCTUnwrap(image.tiffRepresentation)
    let lines = try PageTextRecognition.recognizeLines(data)
    let first = try XCTUnwrap(lines.firstIndex { $0.text.contains("明天") })
    let last = try XCTUnwrap(lines.firstIndex { $0.text.localizedCaseInsensitiveContains("tomorrow") })
    XCTAssertLessThan(first, last)
    let firstBox = try XCTUnwrap(lines[first].bounds)
    let lastBox = try XCTUnwrap(lines[last].bounds)
    XCTAssertLessThan(firstBox.midY, 0.2)
    XCTAssertGreaterThan(lastBox.midY, 0.8)
    XCTAssertLessThan(abs(firstBox.minX - 60 / 800.0), 0.05)
    XCTAssertGreaterThan(lastBox.width, 0)
  }

  func testCorruptPageFailsRecognition() {
    XCTAssertThrowsError(try PageTextRecognition.recognize(Data([0x00, 0x01])))
  }
}

extension RunnerTests {
  func testPdfPhysicalPages() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    var box = CGRect(x: 0, y: 0, width: 120, height: 200)
    let writer = try XCTUnwrap(CGContext(url as CFURL, mediaBox: &box, nil))
    for red in [CGFloat(1), CGFloat(0)] {
      writer.beginPDFPage(nil)
      writer.setFillColor(red: red, green: 0, blue: 1 - red, alpha: 1)
      writer.fill(CGRect(x: 0, y: 100, width: 120, height: 100))
      writer.endPDFPage()
    }
    writer.closePDF()

    let document = try ComicPDF.open(url.path)
    XCTAssertEqual(try ComicPDF.pageCount(document, verify: true), 2)
    for index in [1, 0] {
      let data = try ComicPDF.render(document, index: index, maxEdge: 400)
      let image = try XCTUnwrap(NSBitmapImageRep(data: data))
      XCTAssertEqual(image.pixelsWide, 240)
      XCTAssertEqual(image.pixelsHigh, 400)
      let top = try XCTUnwrap(image.colorAt(x: 120, y: 50)?.usingColorSpace(.deviceRGB))
      XCTAssertEqual(top.redComponent, index == 0 ? 1 : 0, accuracy: 0.05)
      XCTAssertEqual(top.blueComponent, index == 0 ? 0 : 1, accuracy: 0.05)
      let bottom = try XCTUnwrap(image.colorAt(x: 120, y: 350)?.usingColorSpace(.deviceRGB))
      XCTAssertEqual(bottom.greenComponent, 1, accuracy: 0.05)
    }
    XCTAssertThrowsError(try ComicPDF.render(document, index: 2, maxEdge: 400))
    XCTAssertThrowsError(try ComicPDF.render(document, index: 0, maxEdge: 100000))
    let rotated = try XCTUnwrap(PDFDocument(url: url))
    let page = try XCTUnwrap(rotated.page(at: 0))
    page.rotation = 90
    page.setBounds(CGRect(x: 10, y: 0, width: 100, height: 200), for: .cropBox)
    try XCTUnwrap(rotated.dataRepresentation()).write(to: url, options: .atomic)
    let landscape = try ComicPDF.render(ComicPDF.open(url.path), index: 0, maxEdge: 400)
    let bitmap = try XCTUnwrap(NSBitmapImageRep(data: landscape))
    XCTAssertEqual(bitmap.pixelsWide, 400)
    XCTAssertEqual(bitmap.pixelsHigh, 200)
    let right = try XCTUnwrap(bitmap.colorAt(x: 350, y: 100)?.usingColorSpace(.deviceRGB))
    // PDFKit may color-convert the rewritten document on wide-gamut displays.
    XCTAssertGreaterThan(right.redComponent, 0.75)
    XCTAssertLessThan(right.greenComponent, 0.3)
    XCTAssertLessThan(right.blueComponent, 0.3)
    let left = try XCTUnwrap(bitmap.colorAt(x: 50, y: 100)?.usingColorSpace(.deviceRGB))
    XCTAssertEqual(left.greenComponent, 1, accuracy: 0.05)

    try Data([1, 2, 3]).write(to: url, options: .atomic)
    XCTAssertThrowsError(try ComicPDF.open(url.path))
  }
}
