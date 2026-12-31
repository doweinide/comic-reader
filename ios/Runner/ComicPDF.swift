import Foundation
import CoreGraphics
import ImageIO
#if os(macOS)
import FlutterMacOS
#else
import Flutter
#endif

enum ComicPDF {
  // Never share a CGPDFDocument across workers. Bound the number of active
  // bitmaps and keep full PNG encoding off the interactive queue.
  private static let queue = worker("comic_reader.pdf", limit: 1)
  private static let previewQueue = worker("comic_reader.pdf.preview", limit: 2)

  private static func worker(_ name: String, limit: Int) -> OperationQueue {
    let queue = OperationQueue()
    queue.name = name
    queue.qualityOfService = .userInitiated
    queue.maxConcurrentOperationCount = limit
    return queue
  }

  enum Failure: Error { case invalid, locked }

  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "comic_reader/pdf", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard let args = call.arguments as? [String: Any], let path = args["path"] as? String else {
        result(FlutterError(code: "invalid", message: nil, details: nil))
        return
      }
      let preview = args["preview"] as? Bool == true
      let interactive = call.method == "pageSize" ||
        (call.method == "pageCount" && args["verify"] as? Bool != true) ||
        (call.method == "render" && (preview || (args["maxEdge"] as? Int ?? 2560) <= 512))
      let worker = interactive ? previewQueue : queue
      worker.addOperation {
        autoreleasepool {
          do {
            let document = try open(path)
            switch call.method {
            case "pageCount":
              let count = try pageCount(document, verify: args["verify"] as? Bool == true)
              DispatchQueue.main.async { result(count) }
            case "pageSize", "render":
              guard let index = args["index"] as? Int, let edge = args["maxEdge"] as? Int else {
                throw Failure.invalid
              }
              if call.method == "pageSize" {
                let pixels = try pixelSize(document, index: index, maxEdge: edge)
                DispatchQueue.main.async { result([pixels.width, pixels.height]) }
              } else {
                let data = try render(document, index: index, maxEdge: edge, preview: preview)
                DispatchQueue.main.async { result(FlutterStandardTypedData(bytes: data)) }
              }
            default:
              DispatchQueue.main.async { result(FlutterMethodNotImplemented) }
            }
          } catch {
            let code = error as? Failure == .locked ? "locked" : "invalid"
            DispatchQueue.main.async { result(FlutterError(code: code, message: nil, details: nil)) }
          }
        }
      }
    }
  }

  static func open(_ path: String) throws -> CGPDFDocument {
    guard let document = CGPDFDocument(URL(fileURLWithPath: path) as CFURL) else { throw Failure.invalid }
    guard document.isUnlocked else { throw Failure.locked }
    guard (1...100000).contains(document.numberOfPages) else { throw Failure.invalid }
    return document
  }

  static func pageCount(_ document: CGPDFDocument, verify: Bool) throws -> Int {
    let count = document.numberOfPages
    for number in 1...(verify ? count : 1) {
      guard let page = document.page(at: number) else { throw Failure.invalid }
      _ = try pageSize(page)
    }
    return count
  }

  private static func pageSize(_ page: CGPDFPage) throws -> CGSize {
    let box = page.getBoxRect(.cropBox).intersection(page.getBoxRect(.mediaBox))
    guard !box.isEmpty, box.width.isFinite, box.height.isFinite else { throw Failure.invalid }
    return page.rotationAngle % 180 == 0 ? box.size : CGSize(width: box.height, height: box.width)
  }

  private static func geometry(_ document: CGPDFDocument, index: Int, maxEdge: Int)
    throws -> (CGPDFPage, CGSize, Int, Int) {
    guard (0..<document.numberOfPages).contains(index), (1...2560).contains(maxEdge),
          let page = document.page(at: index + 1) else { throw Failure.invalid }
    let size = try pageSize(page)
    let longest = max(size.width, size.height)
    let width = max(1, Int((size.width / longest * CGFloat(maxEdge)).rounded()))
    let height = max(1, Int((size.height / longest * CGFloat(maxEdge)).rounded()))
    return (page, size, width, height)
  }

  static func pixelSize(_ document: CGPDFDocument, index: Int, maxEdge: Int)
    throws -> (width: Int, height: Int) {
    let (_, _, width, height) = try geometry(document, index: index, maxEdge: maxEdge)
    return (width, height)
  }

  static func render(_ document: CGPDFDocument, index: Int, maxEdge: Int,
                     preview: Bool = false) throws -> Data {
    let (page, size, width, height) = try geometry(document, index: index, maxEdge: maxEdge)
    let longest = max(size.width, size.height)
    guard let context = CGContext(data: nil, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { throw Failure.invalid }
    let bounds = CGRect(x: 0, y: 0, width: width, height: height)
    context.setFillColor(gray: 1, alpha: 1)
    context.fill(bounds)
    // Compute rotation and crop in PDF points. Explicit scaling also enlarges
    // smaller pages on systems where getDrawingTransform only scales down.
    let scale = CGFloat(maxEdge) / longest
    guard scale.isFinite else { throw Failure.invalid }
    context.scaleBy(x: scale, y: scale)
    let points = CGRect(origin: .zero, size: size)
    context.concatenate(page.getDrawingTransform(.cropBox, rect: points, rotate: 0, preserveAspectRatio: true))
    context.drawPDFPage(page)
    let data = NSMutableData()
    let type = preview ? "public.jpeg" : "public.png"
    guard let image = context.makeImage(),
          let output = CGImageDestinationCreateWithData(data, type as CFString, 1, nil)
    else { throw Failure.invalid }
    // Use the lossless Sub filter on reading pages instead of testing every
    // PNG filter per scanline. JPEG is reserved for transient previews.
    let properties: [CFString: Any] = preview
      ? [kCGImageDestinationLossyCompressionQuality: 0.88]
      : [kCGImagePropertyPNGDictionary: [kCGImagePropertyPNGCompressionFilter: 0x10]]
    CGImageDestinationAddImage(output, image, properties as CFDictionary)
    guard CGImageDestinationFinalize(output) else { throw Failure.invalid }
    return data as Data
  }
}
