// Drawing primitives shared by the trailer shots. Public coordinates start at top left.
import AppKit

let canvas = CGContext(
  data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
  space: CGColorSpace(name: CGColorSpace.sRGB)!,
  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
)!

func color(_ n: Int) -> NSColor {
  NSColor(
    srgbRed: Double(n >> 16) / 255, green: Double(n >> 8 & 255) / 255, blue: Double(n & 255) / 255,
    alpha: 1)
}
func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect {
  CGRect(x: x, y: 1080 - y - h, width: w, height: h)
}
func scoped(_ draw: () -> Void) {
  canvas.saveGState()
  draw()
  canvas.restoreGState()
}
func box(_ r: CGRect, _ fill: Int, _ radius: Double = 0) {
  canvas.setFillColor(color(fill).cgColor)
  canvas.addPath(CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil))
  canvas.fillPath()
}

func unit(_ x: Double) -> Double { min(1, max(0, x)) }
func smooth(_ x: Double) -> Double {
  let a = unit(x)
  return a * a * (3 - 2 * a)
}
func ease(_ x: Double) -> Double { 1 - pow(1 - unit(x), 4) }
func fade(_ x: Double, _ draw: () -> Void) {
  guard x > 0 else { return }
  if x >= 1 {
    draw()
    return
  }
  scoped {
    canvas.setAlpha(x)
    canvas.beginTransparencyLayer(auxiliaryInfo: nil)
    draw()
    canvas.endTransparencyLayer()
  }
}
func backdrop(_ dark: Bool, _ tint: Int, _ x: Double = 1330, _ y: Double = 480) {
  let base = dark ? 0x040406 : paper
  box(rect(0, 0, 1920, 1080), base)
  let g = CGGradient(
    colorsSpace: canvas.colorSpace, colors: [color(tint).cgColor, color(base).cgColor] as CFArray,
    locations: [0, 1])!
  let c = CGPoint(x: x, y: 1080 - y)
  canvas.drawRadialGradient(
    g, startCenter: c, startRadius: 0, endCenter: c, endRadius: 1020, options: [])
}
func text(
  _ str: String, _ x: Double, _ y: Double, _ size: Double, _ fg: Int = ink,
  _ weight: NSFont.Weight = .semibold, _ center: Bool = false, alpha: Double = 1
) {
  let font = NSFont.systemFont(ofSize: size, weight: weight)
  let s = NSAttributedString(
    string: str,
    attributes: [
      .font: font, .foregroundColor: color(fg).withAlphaComponent(alpha), .kern: -size * 0.027,
    ])
  s.draw(at: CGPoint(x: x - (center ? s.size().width / 2 : 0), y: 1080 - y - s.size().height))
}
func draw(
  _ im: CGImage, _ x: Double, _ y: Double, _ w: Double, _ radius: Double = 0, _ shadow: Bool = false
) {
  let r = rect(x, y, w, w * Double(im.height) / Double(im.width))
  if shadow {
    scoped {
      canvas.setShadow(
        offset: CGSize(width: 0, height: -24), blur: 52,
        color: color(0x122340).withAlphaComponent(0.22).cgColor)
      box(r, white, radius)
    }
  }
  scoped {
    if radius > 0 {
      canvas.addPath(
        CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil))
      canvas.clip()
    }
    canvas.draw(im, in: r)
  }
}

func focus(
  _ im: CGImage, _ cx: Double, _ cy: Double, _ w: Double, _ radius: Double = 32,
  _ shadow: Bool = true
) {
  draw(im, cx - w / 2, cy - w * Double(im.height) / Double(im.width) / 2, w, radius, shadow)
}
func device(_ key: String, _ x: Double, _ y: Double, _ w: Double) {
  let im = still(key)
  let h = w * Double(im.height) / Double(im.width)
  let r = rect(x - w / 2, y - h / 2, w, h)
  let rim = w * 0.029
  scoped {
    canvas.setShadow(
      offset: CGSize(width: 0, height: -30), blur: 55,
      color: color(ink).withAlphaComponent(0.29).cgColor)
    box(r.insetBy(dx: -rim, dy: -rim), 0x93959a, w * 0.11)
  }
  box(r.insetBy(dx: 2 - rim, dy: 2 - rim), 0x111115, w * 0.11 - 2)
  draw(im, x - w / 2, y - h / 2, w, w * 0.082)
}
func tap(_ t: Double, _ x: Double, _ y: Double, _ light: Bool = false) {
  guard t >= 0 && t < 0.58 else { return }
  let q = ease(t / 0.58)
  scoped {
    let c = color(light ? white : 0x248aff)
    let r = 14 + 47 * q
    canvas.setFillColor(c.withAlphaComponent(0.23 * (1 - q)).cgColor)
    canvas.fillEllipse(in: rect(x - r, y - r, 2 * r, 2 * r))
    canvas.setLineWidth(5)
    canvas.setStrokeColor(c.withAlphaComponent(1 - smooth(t / 0.58)).cgColor)
    canvas.strokeEllipse(in: rect(x - r, y - r, 2 * r, 2 * r))
  }
}
func pointer(_ x: Double, _ y: Double) {
  scoped {
    canvas.translateBy(x: x, y: 1080 - y)
    canvas.scaleBy(x: 1.18, y: -1.18)
    canvas.setShadow(offset: CGSize(width: 0, height: -2), blur: 4, color: NSColor.black.cgColor)
    canvas.setLineJoin(.round)
    canvas.setLineWidth(2.6)
    canvas.setStrokeColor(NSColor.white.cgColor)
    canvas.setFillColor(NSColor.black.cgColor)
    for (a, b) in [(0, 0), (0, 31), (8, 23), (14, 36), (20, 33), (14, 21), (26, 21), (0, 0)] {
      let point = CGPoint(x: a, y: b)
      if a == 0 && b == 0 && canvas.isPathEmpty {
        canvas.move(to: point)
      } else {
        canvas.addLine(to: point)
      }
    }
    canvas.drawPath(using: .fillStroke)
  }
}

func mix(_ a: Double, _ b: Double, _ p: Double) -> Double { a + (b - a) * p }

// Start and stop at rest, with a little more speed at mid-travel than a crossfade.
func travel(_ t: Double, _ start: Double, _ duration: Double) -> Double {
  let u = unit((t - start) / duration)
  return u * u * u * (10 + u * (6 * u - 15))
}
func settle(_ t: Double) -> Double {
  let x = unit(t)
  return 1 - pow(1 - x, 3) * cos(4.6 * x)
}
func stage(_ x: Double, _ y: Double, _ scale: Double = 1, _ roll: Double = 0, _ layer: () -> Void) {
  guard scale > 0 else { return }
  scoped {
    canvas.translateBy(x: x, y: 1080 - y)
    canvas.rotate(by: -roll)
    canvas.scaleBy(x: scale, y: scale)
    canvas.translateBy(x: -960, y: -540)
    layer()
  }
}
func disc(_ x: Double, _ y: Double, _ r: Double, _ tint: Int) {
  guard r > 0 else { return }
  canvas.setFillColor(color(tint).cgColor)
  canvas.fillEllipse(in: rect(x - r, y - r, r * 2, r * 2))
}
func spotlight(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ t: Double, _ tint: Int) {
  guard t > 0 && t < 1 else { return }
  let p = sin(t * .pi)
  let area = rect(x - w / 2, y - h / 2, w, h).insetBy(dx: -5 * p, dy: -5 * p)
  let path = CGPath(
    roundedRect: area, cornerWidth: h * 0.27, cornerHeight: h * 0.27, transform: nil)
  scoped {
    canvas.setFillColor(color(tint).withAlphaComponent(0.09 * p).cgColor)
    canvas.setStrokeColor(color(tint).withAlphaComponent(0.85 * p).cgColor)
    canvas.setLineWidth(3)
    canvas.addPath(path)
    canvas.drawPath(using: .fillStroke)
  }
}
func gradient(_ r: CGRect, _ shades: [NSColor]) {
  let g = CGGradient(
    colorsSpace: canvas.colorSpace, colors: shades.map(\.cgColor) as CFArray,
    locations: nil)!
  scoped {
    canvas.clip(to: r)
    canvas.drawLinearGradient(
      g, start: CGPoint(x: r.minX, y: r.midY),
      end: CGPoint(x: r.maxX, y: r.midY), options: [])
  }
}

// Reveal each glyph through the same baseline, preserving the final typeset kerning.
func reveal(
  _ t: Double, _ str: String, _ x: Double, _ y: Double, _ size: Double,
  _ fg: Int, _ center: Bool = false, _ stagger: Double = 0.032
) {
  guard t > 0 else { return }
  let s = NSAttributedString(
    string: str,
    attributes: [
      .font: NSFont.systemFont(ofSize: size, weight: .bold), .foregroundColor: color(fg),
      .kern: -size * 0.027,
    ])
  let left = center ? x - s.size().width / 2 : x
  let line = CTLineCreateWithAttributedString(s)
  let base = 1080 - y - s.size().height
  if t >= 0.54 + stagger * Double(s.length) {
    s.draw(at: CGPoint(x: left, y: base))
    return
  }
  scoped {
    canvas.clip(
      to: rect(left - 14, y - size * 0.12, s.size().width + 28, s.size().height + size * 0.12))
    for i in 0..<s.length {
      let p = ease((t - stagger * Double(i)) / 0.54)
      if p == 0 { break }
      let offset = CTLineGetOffsetForStringIndex(line, i, nil)
      s.attributedSubstring(from: NSRange(location: i, length: 1)).draw(
        at: CGPoint(x: left + offset, y: base - (1 - p) * size * 1.23))
    }
  }
}
func caption(
  _ t: Double, _ str: String, _ x: Double, _ y: Double, _ size: Double,
  _ fg: Int, _ center: Bool = false
) {
  let p = ease(t / 0.58)
  guard p > 0 else { return }
  text(str, x, y + 32 * (1 - p), size, fg, .medium, center, alpha: p)
}
func heading(
  _ t: Double, _ first: String, _ second: String, _ note: String,
  _ dark: Bool = false, _ x: Double = 145, _ accent: Int = 0x1665ce
) {
  // Match both headline lines to the narrower text column, even during camera moves.
  let available = x > 1100 ? 720.0 : 790.0
  func fit(_ str: String, _ size: Double, _ weight: NSFont.Weight) -> Double {
    let width = (str as NSString).size(withAttributes: [
      .font: NSFont.systemFont(ofSize: size, weight: weight), .kern: -size * 0.027,
    ]).width
    return size * min(1, available / width)
  }
  let size = min(fit(first, 101, .bold), fit(second, 101, .bold))
  let delay = min(0.032, 0.31 / Double(max(first.count, second.count)))
  reveal(t, first, x, 316 + 101 - size, size, dark ? white : ink, false, delay)
  reveal(t - 0.15, second, x, 445, size, accent, false, delay)
  caption(t - 0.44, note, x + 3, 635, fit(note, 38, .medium), dark ? 0xc2cad8 : gray)
}

// Each strip follows the projection of a bent sheet hinged at the spine.
// Reverse the visible texture after it turns edge-on. Shade from the local normal.
func turnPage(
  _ front: CGImage, _ back: CGImage, _ spine: Double, _ cy: Double,
  _ w: Double, _ p: Double
) {
  let h = w * 1.5
  if p <= 0 || p >= 1 {
    draw(p <= 0 ? front : back, p <= 0 ? spine : spine - w, cy - h / 2, w)
    return
  }
  let bend = sin(.pi * p)
  let count = 84
  let shade = NSColor.black.withAlphaComponent(0.48 * bend)
  let reach = w * (1 - 0.58 * bend)
  gradient(rect(spine - reach, cy - h / 2, reach * 2, h), [.clear, shade, .clear])
  func project(_ u: Double) -> (Double, Double) {
    let angle = .pi * p + (0.45 - 0.72 * u) * bend
    let depth = 1 / (1 - 0.24 * u * sin(angle))
    return (spine + w * u * cos(angle) * depth, h * depth)
  }
  var a = project(0)
  // Draw the far edge first where paper curls back on itself.
  for i in 0..<count {
    let u = Double(i) / Double(count)
    let b = project(Double(i + 1) / Double(count))
    defer { a = b }
    let reverse = b.0 < a.0
    let image = reverse ? back : front
    let dx = abs(b.0 - a.0)
    if dx < 0.04 { continue }
    let step = Double(image.width) / Double(count)
    let start = Double(reverse ? count - i - 1 : i) * step
    let src = CGRect(
      x: floor(start), y: 0, width: ceil(start + step) - floor(start),
      height: Double(image.height))
    guard let sliver = image.cropping(to: src) else { continue }
    let height = (a.1 + b.1) / 2
    let area = rect(min(a.0, b.0) - 0.55, cy - height / 2, dx + 1.1, height)
    canvas.draw(sliver, in: area)
    let light = (reverse ? -0.32 : 0.19) * bend * (0.66 + 0.34 * cos(5 * u))
    canvas.setFillColor(
      (reverse ? NSColor.black : NSColor.white).withAlphaComponent(abs(light)).cgColor)
    canvas.fill(area)
  }
}
