import Foundation
import ImageIO
import Vision
#if os(macOS)
import FlutterMacOS
#else
import Flutter
#endif

enum PageTextRecognition {
  private static let queue = DispatchQueue(label: "comic_reader.page_ocr", qos: .utility)

  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "comic_reader/page_ocr", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "recognize" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let arguments = call.arguments as? [String: Any],
            let bytes = arguments["bytes"] as? FlutterStandardTypedData else {
        result(FlutterError(code: "bad_args", message: "缺少漫画页图像", details: nil))
        return
      }
      let data = bytes.data
      let withBounds = arguments["withBounds"] as? Bool ?? false
      queue.async {
        autoreleasepool {
          do {
            let lines = try recognizeLines(data)
            DispatchQueue.main.async {
              if withBounds {
                result(lines.map(\.channelValue))
              } else {
                result(lines.map(\.text).joined(separator: "\n"))
              }
            }
          } catch {
            let message = error.localizedDescription
            let code = recognitionUnavailable(error) ? "OCR_UNAVAILABLE" : "OCR_PAGE"
            DispatchQueue.main.async {
              result(FlutterError(code: code, message: message, details: nil))
            }
          }
        }
      }
    }
  }

  static func recognize(_ data: Data) throws -> String {
    try recognizeLines(data).map(\.text).joined(separator: "\n")
  }

  struct Line {
    let text: String
    let bounds: CGRect?

    var channelValue: [String: Any] {
      guard let box = bounds else { return ["text": text] }
      return ["text": text, "x": Double(box.minX), "y": Double(box.minY),
              "w": Double(box.width), "h": Double(box.height)]
    }
  }

  static func recognizeLines(_ data: Data) throws -> [Line] {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
          let width = info[kCGImagePropertyPixelWidth] as? Int, width > 0,
          let height = info[kCGImagePropertyPixelHeight] as? Int, height > 0 else {
      throw invalidImage()
    }
    // Bound the decoded bitmap before passing it to Vision, including for strip comics.
    let scale = min(1, sqrt(12_000_000 / (Double(width) * Double(height))))
    let longSide = max(1, min(16_384, Int(Double(max(width, height)) * scale)))
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: longSide,
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
      throw invalidImage()
    }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    guard let supported = try? request.supportedRecognitionLanguages() else {
      throw UnavailableLanguages()
    }
    let languages = ["zh-Hans", "zh-Hant", "ja-JP", "en-US"].filter(supported.contains)
    guard !languages.isEmpty else { throw UnavailableLanguages() }
    request.recognitionLanguages = languages
    if #available(iOS 16, macOS 13, *) { request.automaticallyDetectsLanguage = true }

    let isStrip = image.height > 2400 && image.height > image.width * 3
    let tileHeight = isStrip ? min(image.height, max(1600, image.width * 2)) : image.height
    let overlap = 160
    var lines: [Line] = []
    var top = 0
    while top < image.height {
      let bottom = min(top + tileHeight, image.height)
      let rect = CGRect(x: 0, y: top, width: image.width, height: bottom - top)
      guard let tile = top == 0 && bottom == image.height ? image : image.cropping(to: rect) else {
        throw invalidImage()
      }
      try autoreleasepool {
        try VNImageRequestHandler(cgImage: tile).perform([request])
        for observation in request.results ?? [] {
          guard let text = observation.topCandidates(1).first?.string, !text.isEmpty else { continue }
          let box = observation.boundingBox.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
          var pageBox: CGRect?
          if !box.isEmpty {
            // Vision measures up from the bottom of this tile. The channel measures
            // down from the top of the whole, EXIF-oriented page.
            let tileTop = rect.minY + (1 - box.maxY) * rect.height
            let tileBoxHeight = box.height * rect.height
            let center = tileTop + tileBoxHeight / 2
            if top > 0 && center < CGFloat(top + overlap / 2) { continue }
            if bottom < image.height && center >= CGFloat(bottom - overlap / 2) { continue }
            pageBox = CGRect(x: box.minX, y: tileTop / CGFloat(image.height),
                             width: box.width, height: tileBoxHeight / CGFloat(image.height))
          }
          lines.append(Line(text: text, bounds: pageBox))
        }
      }
      if bottom == image.height { break }
      top = bottom - overlap
    }
    return lines
  }

  private static func invalidImage() -> NSError {
    NSError(domain: "ComicReader.PageOCR", code: 1,
            userInfo: [NSLocalizedDescriptionKey: "无法解码漫画页图像"])
  }

  private static func recognitionUnavailable(_ error: Error) -> Bool {
    if error is UnavailableLanguages { return true }
    let failure = error as NSError
    guard failure.domain == VNErrorDomain, let code = VNErrorCode(rawValue: failure.code) else {
      return false
    }
    switch code {
    case .notImplemented, .invalidModel, .unsupportedRevision, .unsupportedRequest, .dataUnavailable:
      return true
    default:
      return false
    }
  }

  private struct UnavailableLanguages: LocalizedError {
    var errorDescription: String? { "系统没有可用的文字识别语言" }
  }
}
