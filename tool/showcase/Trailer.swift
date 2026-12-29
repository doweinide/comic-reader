// Swift + Core Graphics compositor. Coordinates in the storyboard start at top left.
import AppKit

let fps = 30
let cuts: [Double] = [0, 4, 10, 16, 22, 26, 32, 38, 42, 46, 52, 58, 62, 72, 80, 84]
let width = 1920
let height = 1080
let paper = 0xf5f5f7
let ink = 0x111114
let white = 0xffffff
let gray = 0x61616a
let screens = "docs/media"
let fixtures = "test/fixtures/showcase"

func load(_ path: String) -> CGImage {
  guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
    let image = CGImageSourceCreateImageAtIndex(
      source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
  else { fatalError("Missing artwork: \(path)") }
  return image
}

let covers = (1...8).map { load("\(fixtures)/\($0).jpg") }
let logo = load("assets/icon/comicReader.png")
let stills = Dictionary(
  uniqueKeysWithValues: [
    "shelf", "mobile", "search", "reader", "bookmarks", "desktop", "selection", "editor", "spread",
    "blue", "picker", "album", "organize", "online", "chapters", "download", "sources", "bt-search",
    "bt-select", "bt-task", "sync", "sync-options", "settings",
  ].map { key in
    let folder =
      ["shelf", "mobile", "search", "reader", "bookmarks"].contains(key)
      ? screens : "tool/showcase/frames"
    return (key, load("\(folder)/\(key).jpg"))
  })
func still(_ key: String) -> CGImage { stills[key]! }
// Trim status bars and unused margins for legible close-ups. Values use Flutter layout pixels.
func crop(_ key: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGImage {
  still(key).cropping(to: CGRect(x: x * 2, y: y * 2, width: w * 2, height: h * 2))!
}
let page = crop("desktop", 212, 0, 600, 900)
let panel = crop("desktop", 220, 538, 584, 354)
let editor = crop("editor", 14, 95, 996, 710)
let selection = crop("selection", 212, 0, 600, 900)
let result = crop("search", 0, 0, 390, 332)
let album = crop("album", 0, 0, 390, 447)
let ai = crop("organize", 0, 160, 390, 674)
let remote = crop("sources", 0, 0, 480, 630)
let btFind = crop("bt-search", 0, 0, 480, 300)
let btTask = crop("bt-task", 0, 0, 480, 520)
let syncChoices = crop("sync-options", 0, 362, 390, 479)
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
  _ weight: NSFont.Weight = .semibold, _ center: Bool = false
) {
  let font = NSFont.systemFont(ofSize: size, weight: weight)
  let s = NSAttributedString(
    string: str, attributes: [.font: font, .foregroundColor: color(fg), .kern: -size * 0.027])
  s.draw(at: CGPoint(x: x - (center ? s.size().width / 2 : 0), y: 1080 - y - s.size().height))
}
func lift(_ t: Double, _ draw: () -> Void) {
  let p = ease(t / 0.75)
  scoped {
    canvas.translateBy(x: 0, y: -50 * (1 - p))
    fade(smooth(t / 0.42), draw)
  }
}
func heading(
  _ t: Double, _ first: String, _ second: String, _ note: String,
  _ dark: Bool = false, _ x: Double = 145, _ accent: Int = 0x1665ce
) {
  lift(t) { text(first, x, 323, 97, dark ? white : ink, .bold) }
  lift(t - 0.14) { text(second, x, 447, 97, accent, .bold) }
  lift(t - 0.38) { text(note, x + 3, 633, 38, dark ? 0xb7bac6 : gray, .medium) }
}
func demo(_ label: String, _ dark: Bool = false) {
  text(label, 150, 957, 26, dark ? 0xb4b4bf : gray, .regular)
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
// Normalised image coordinates for a camera that tracks the same object while zooming.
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
// Move labels out before the next ones appear, even when a transition spans two beats.
func leave(_ p: Double, _ layer: () -> Void) {
  let travel = smooth(p / 0.54)
  scoped {
    canvas.translateBy(x: 0, y: 76 * travel)
    fade(1 - travel, layer)
  }
}
func enter(_ p: Double, _ layer: () -> Void) {
  let travel = smooth((p - 0.42) / 0.58)
  scoped {
    canvas.translateBy(x: 0, y: -64 * (1 - travel))
    fade(travel, layer)
  }
}
func intro(_ t: Double) {
  backdrop(false, 0xd7e7ff, 960, 690)
  let k = ease((t - 0.05) / 1.3)
  let stop = smooth((t - 1.6) / 1.0)
  for j in [-3, 3, -2, 2, -1, 1, 0] {
    let d = Double(j)
    let angle = d * (0.023 + 0.044 * k)
    let w = (350 - abs(d) * 18) * (1 + 0.07 * t)
    let x = 960 + d * (162 + 154 * k)
    let y = 693 + 19 * d * d + stop * 830 - 12 * t
    scoped {
      canvas.translateBy(x: x, y: 1080 - y)
      canvas.rotate(by: -angle)
      canvas.translateBy(x: -960, y: -540)
      focus(covers[(j + 8) % 8], 960, 540, w, 24)
    }
  }
  let center = 1 - stop
  fade(center) { text("Comic Reader", 960, 126 - 45 * stop, 148, ink, .bold, true) }
  fade(smooth((stop - 0.44) / 0.56)) {
    focus(logo, 960, 363 + 50 * center, 166, 38)
    text("你的漫画，你的书架。", 960, 506 + 45 * center, 108, ink, .bold, true)
    text("本地优先   ·   开源   ·   跨设备", 960, 680 + 40 * center, 41, gray, .medium, true)
  }
}
func library(_ t: Double) {
  let p = smooth((t - 2.25) / 1.3)
  backdrop(false, 0xe0eaff, 890, 600)
  lift(t) { text("翻开上次读到的那一页。", 960, 63, 84, ink, .bold, true) }
  let w = 1750 - 414 * p
  focus(still("shelf"), 960 - 164 * p, 610 + 210 * (1 - ease(t / 1.0)) + 7 * t, w, 28)
  device("mobile", 2150 - 590 * p, 618 - 8 * t, 356)
  if t > 3.4 {
    lift(t - 3.4) { text("图片目录     ZIP / CBZ     TAR / CBT", 751, 967, 34, gray, .medium, true) }
  }
}
func modes(_ t: Double) {
  backdrop(true, 0x182b4b, 1360, 560)
  let q = smooth((t - 1.5) / 0.85)
  leave(q) {
    heading(t, "竖着滑。", "也能一页页翻。", "从左往右，或从右往左，随时切换。", true, 144, 0x91c9ff)
    device("settings", 1240 - 90 * q, 551 + 92 * (1 - ease(t)), 384)
    device("reader", 1582 + 90 * q, 540 - 7 * t, 404)
  }
  enter(q) {
    text("横过来，双页一起看。", 960, 40, 80, white, .bold, true)
    focus(still("spread"), 960, 620 + 130 * (1 - q), 1088 + 10 * t, 24, false)
  }
}
func drag(_ t: Double) {
  backdrop(true, 0x1c2a41, 1310, 460)
  let release = smooth((t - 3.1) / 0.58)
  fade(1 - release) {
    heading(t, "按住鼠标右键，", "框住喜欢的画面。", "松开后编辑书签。手机上双击后拖动。", true, 142, 0xff797d)
    let p = smooth((t - 0.94) / 2.07)
    let w = 708.0
    let x = 1090.0
    let y = 12.0 - 98 * smooth((t - 0.15) / 0.75)
    draw(page, x, y, w, 10)
    let scale = w / 600
    let a = x + 8 * scale
    let b = y + 538 * scale
    let dx = 584 * scale * p
    let dy = 354 * scale * p
    if p > 0 {
      scoped {
        canvas.clip(to: rect(a - 4, b - 4, dx + 8, dy + 8))
        draw(selection, x, y, w)
      }
      canvas.setStrokeColor(NSColor.white.cgColor)
      canvas.setLineWidth(2.5)
      canvas.stroke(rect(a, b, dx, dy))
    }
    tap(t - 0.94, a, b, true)
    pointer(a + dx + 90 * (1 - ease(t / 0.94)), b + dy - 55 * (1 - ease(t / 0.94)))
  }
  fade(release) {
    let w = 1260.0 + 150 * (1 - release)
    focus(editor, 960, 539, w, 23, false)
    let x = 960 + w * 0.44
    let y = 539 - w * 0.322
    pointer(x - 310 * (1 - smooth((t - 3.65) / 1.64)), y + 285 * (1 - smooth((t - 3.65) / 1.64)))
    tap(t - 5.38, x, y, true)
  }
}
func saved(_ t: Double) {
  backdrop(true, 0x211f30, 720, 500)
  device("bookmarks", 524, 590 - 50 * ease(t / 0.9), 429 + 3 * t)
  lift(t) { text("一页，多个书签。", 873, 220, 96, white, .bold) }
  lift(t - 0.25) { text("单独写注释、加标签，还能跨页框选。", 880, 368, 40, 0xb6b7c0, .medium) }
  lift(t - 0.42) { focus(panel, 1243, 687, 630 + 9 * t, 22, false) }
}
func colours(_ t: Double) {
  let q = smooth((t - 2.92) / 0.86)
  backdrop(false, 0xbddeff, 1280 - 640 * q, 474)
  let x = 1390.0
  let y = 540.0
  let w = 618 - 192 * q
  let cy = y + 199 * (1 - q)
  focus(still("blue"), x, cy, w)
  fade(1 - q) { focus(still("picker"), x, cy, w, 32, false) }
  let startY = cy - w * 844 / 780
  tap(t - 1.2, x + w * 0.131, startY + w * 0.298)
  heading(t, "记得那片蓝？", "按颜色找图。", "调整色调与准确度，筛出相近的漫画页。")
  let colours = [0xf45756, 0xff9947, 0xffdb5a, 0x58c99c, 0x2465ba, 0x975bd7]
  for (i, c) in colours.enumerated() {
    let u = ease((t - 0.27 - 0.068 * Double(i)) / 0.6)
    let r = (i == 4 ? 37.0 : 27.0) * u
    let px = 185 + Double(i) * 90
    if i == 4 && t > 1.1 { box(rect(px - 46, 779 - 46, 92, 92), white, 46) }
    box(rect(px - r, 779 - r, 2 * r, 2 * r), c, r)
  }
  tap(t - 3.2, 545, 779)
}
func dialogue(_ t: Double) {
  let q = smooth((t - 2.52) / 0.78)
  backdrop(false, 0xd3eafa, 580, 440)
  let w = 907 - 110 * q
  let cx = 571 - 150 * q
  focus(result, cx, 540, w)
  tap(t - 2.46, cx - w * 0.217, 540 + w * 0.329)
  leave(q) {
    heading(t, "一句台词，", "直达原页。", "搜索已识别的文字，点中结果。", false, 1135, 0x0066cc)
  }
  enter(q) {
    device("reader", 1420 + 180 * (1 - q), 542, 434)
    text("第 15 页", 856, 503, 49, ink, .semibold)
  }
}

func people(_ t: Double) {
  backdrop(false, 0xf4dcea, 1157, 585)
  heading(t, "只记得主角？", "打开角色相册。", "本机分析出场画面，分组后还能手动调整。", false, 121, 0x9e437d)
  focus(album, 1405, 558 + 86 * (1 - ease(t)), 683 + 12 * t)
  demo("演示相册  ·  预置角色分组")
}
func organize(_ t: Double) {
  backdrop(false, 0xd1e7dc, 547, 574)
  let w = 664 + 18 * t
  scoped {
    canvas.clip(to: rect(100, 0, 870, 1080))
    focus(ai, 515, 664 - 244 * smooth(t / 3.75), w)
  }
  heading(t, "让 AI 读书名，", "建议分组和标签。", "自配模型接口，预览后再决定是否应用。", false, 970, 0x127457)
  text("模拟建议  ·  仅发送公开漫画书名和批次编号", 974, 941, 28, gray, .regular)
}
func online(_ t: Double) {
  let q = smooth((t - 2.0) / 0.94)
  backdrop(true, 0x142c47, 960, 450)
  leave(q) {
    for (j, id) in [3, 6, 2, 1, 5, 7].enumerated() {
      let d = Double(j) - 2.5
      focus(
        covers[id], 960 + d * (330 + 15 * t),
        855 + 16 * d * d + 120 * (1 - ease((t - Double(j) * 0.065) / 0.9)), 302, 24, false)
    }
    lift(t) { text("从书架，走向在线。", 960, 266, 130, white, .bold, true) }
  }
  enter(q) {
    device("online", 580 + 380 * (1 - q), 553, 516 + 3 * t)
    text("输入一次。", 1030, 310, 100, white, .bold)
    text("多源同时搜。", 1030, 443, 100, 0x7cc7ff, .bold)
    text("按来源查看结果，点封面打开目录。", 1035, 628, 40, 0xc3c6ce, .medium)
    text("模拟书目  ·  演示来源分组", 1036, 945, 28, 0xb4b4bf, .regular)
    tap(t - 5.22, 410, 435, true)
  }
}
func downloads(_ t: Double) {
  let q = smooth((t - 2.3) / 0.55)
  backdrop(false, 0xffdfda, 1400, 540)
  let w = 590.0
  let y = 69 - 97 * smooth(t / 5.2)
  let x = 1098.0
  draw(still("chapters"), x, y, w, 42, true)
  fade(q) { draw(still("download"), x, y, w, 42) }
  tap(t - 1, x + 238, y + 280)
  tap(t - 2.17, x + 446, y + 369)
  tap(t - 2.9, x + 532, y + 483)
  tap(t - 3.45, x + 532, y + 553)
  tap(t - 4.95, x + 520, y + 94)
  leave(q) { heading(t, "加入追更，", "新章一目了然。", "在「我的追更」中检查最新章节。", false, 142, 0xc9324c) }
  enter(q) { heading(t - 2.16, "选好章节，", "留到离线读。", "整章下载完成后，断网也能看。", false, 142, 0xc9324c) }
  demo("演示书目  ·  模拟章节目录")
}
func servers(_ t: Double) {
  backdrop(false, 0xe7e5fa, 1400, 480)
  lift(t) { text("接入你的书库。", 142, 216, 92, ink, .bold) }
  for (i, name) in ["Komga", "Kavita", "WebDAV"].enumerated() {
    lift(t - 0.2 - Double(i) * 0.18) { text(name, 145, 382 + 120 * Double(i), 96, 0x5955b8, .bold) }
  }
  lift(t - 0.74) { text("也可以导入订阅，管理自定义漫画源。", 149, 825, 37, gray, .medium) }
  focus(remote, 1400, 557, 667 + 11 * t)
  tap(t - 1.6, 1201, 301)
}
func torrents(_ t: Double) {
  backdrop(true, 0x202330, 986, 590)
  let choose = smooth((t - 2.52) / 0.6)
  let ready = smooth((t - 5.55) / 0.62)
  leave(choose) {
    lift(t) { text("连接 qBittorrent", 960, 108, 92, white, .bold, true) }
    lift(t - 0.2) { text("用已启用的插件搜索 BT 资源，也能粘贴磁力链接或打开种子。", 960, 256, 39, 0xc0c3ce, .medium, true) }
    focus(btFind, 960, 650, 939 + 9 * t, 32, false)
    tap(t - 2.45, 1329, 808)
  }
  enter(choose) {
    leave(ready) {
      heading(t - 2.58, "只想看一卷？", "选它就好。", "先看所需空间，再交给下载器。", true, 145, 0x78bbff)
      device("bt-select", 1405, 545, 527)
      tap(t - 3.8, 1188, 364)
      tap(t - 5.5, 1405, 974)
    }
  }
  enter(ready) {
    let p = ease((t - 6.3) / 2.2)
    heading(t - 5.75, "首张下载完成，", "就能边下边读。", "适用于图片卷，只打开已下载完整的图片。", true, 119, 0x89dcd2)
    let w = 786 + 42 * p
    focus(btTask, 1394, 557 - 15 * p, w, 32, false)
    tap(t - 8.3, 1690, 877)
  }
  demo("模拟下载器和索引数据  ·  仅使用有权访问的资源", true)
}
func sync(_ t: Double) {
  let p = smooth((t - 2.35) / 0.92)
  let q = smooth((t - 5.18) / 0.86)
  backdrop(false, 0xd4e8ff, 960, 575)
  leave(p) {
    heading(t, "同一局域网，", "配对后同步。", "电脑和手机直接连接，无需中心服务器。")
    device("sync", 1390, 585 - 45 * ease(t), 431)
    tap(t - 2.36, 1521, 104)
    demo("模拟设备  ·  同步中心")
  }
  enter(p) {
    leave(q) {
      focus(syncChoices, 520, 540, 699)
      heading(t - 2.56, "你选什么，", "就同步什么。", "双方都勾选的内容才会交换。", false, 1002, 0x1968c6)
    }
  }
  enter(q) {
    text("换个屏幕，继续读。", 960, 75, 90, ink, .bold, true)
    focus(still("shelf"), 800, 614, 1350 + 10 * t, 27)
    device("mobile", 1440 + 500 * (1 - q), 593, 355)
  }
}
func closing(_ t: Double) {
  backdrop(false, 0xffffff, 960, 428)
  focus(logo, 960, 297 + 48 * (1 - ease(t / 0.58)), 185, 43)
  lift(t) { text("Comic Reader", 960, 462, 136, ink, .bold, true) }
  lift(t - 0.13) {
    text("macOS     Windows     iOS     Android", 960, 661, 44, gray, .medium, true)
  }
  lift(t - 0.36) {
    text("github.com/doweinide/comic-reader", 960, 831, 44, 0x0665c4, .semibold, true)
  }
  lift(t - 0.48) {
    text(
      "Pepper & Carrot · David Revoy · CC BY 4.0（封一裁切）     Manga Rider 5 · Godai · CC BY-SA 4.0",
      960, 963, 28, gray, .medium, true)
    text(
      "月刊マンガ・マン · 東京漫画新聞社     少女倶楽部 · 講談社     封面出处见项目 README", 960, 1007, 26, gray, .regular, true)
  }
}

let scenes: [(Double) -> Void] = [
  intro, library, modes, drag, saved, colours, dialogue, people, organize, online, downloads,
  servers, torrents, sync, closing,
]

func frame(_ time: Double) {
  let i = cuts.lastIndex(where: { $0 <= time })!
  let t = time - cuts[i]
  // Cut on the downbeat. Each incoming headline has its own staggered entrance.
  scenes[i](t)
}

// Chapter boundaries and picture cuts share a clock so seeking lands on the correct shot.
func writeChapters() throws {
  let titles = [
    "Comic Reader", "书架与续读", "单页、双页与连续滚动", "右键框选", "分镜书签",
    "按颜色找图", "台词跳页", "角色相册", "AI 整理", "多源搜索", "追更与离线下载",
    "自建书库", "BT 搜索、选卷与边下边读", "局域网同步", "项目地址",
  ]
  precondition(titles.count == scenes.count)
  var metadata = ";FFMETADATA1\ntitle=Comic Reader\n"
  for (i, title) in titles.enumerated() {
    metadata +=
      "[CHAPTER]\nTIMEBASE=1/1000\nSTART=\(Int(cuts[i]*1000))\nEND=\(Int(cuts[i+1]*1000))\ntitle=\(title)\n"
  }
  try metadata.write(toFile: "build/showcase/chapters.txt", atomically: true, encoding: .utf8)
}

@main enum Trailer {
  static func main() throws {
    NSGraphicsContext.current = NSGraphicsContext(cgContext: canvas, flipped: false)
    canvas.interpolationQuality = .high
    precondition(scenes.count == cuts.count - 1)
    let end = cuts.last!
    if CommandLine.arguments.contains("--proof") {
      for stamp in CommandLine.arguments.dropFirst(2) {
        guard let time = Double(stamp), time >= 0, time < end else { continue }
        frame(time)
        let url = URL(fileURLWithPath: "build/showcase/p-\(stamp).jpg")
        let encoder = CGImageDestinationCreateWithURL(
          url as CFURL, "public.jpeg" as CFString, 1, nil)!
        CGImageDestinationAddImage(encoder, canvas.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(encoder))
      }
      return
    }
    try writeChapters()
    try soundtrack(seconds: end)
    for i in 0..<Int(end) * fps {
      autoreleasepool {
        frame(Double(i) / Double(fps))
        let bytes = Data(bytesNoCopy: canvas.data!, count: width * height * 4, deallocator: .none)
        FileHandle.standardOutput.write(bytes)
      }
    }
  }
}
