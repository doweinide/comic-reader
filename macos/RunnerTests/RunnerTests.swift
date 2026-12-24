import Cocoa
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
