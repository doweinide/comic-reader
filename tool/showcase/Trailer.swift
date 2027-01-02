// Swift + Core Graphics compositor. Coordinates in the storyboard start at top left.
import AppKit

enum TrailerLanguage: String {
  case zh, en, ja
}

let language = TrailerLanguage(
  rawValue: ProcessInfo.processInfo.environment["TRAILER_LANG"] ?? "zh")!

func localized(_ zh: String, _ en: String, _ ja: String) -> String {
  switch language {
  case .zh: return zh
  case .en: return en
  case .ja: return ja
  }
}

let fps = 60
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
    "detail", "shelf", "mobile", "search", "reader", "bookmarks", "desktop", "selection", "editor",
    "spread",
    "blue", "picker", "album", "organize", "online", "chapters", "download", "sources", "bt-search",
    "bt-select", "bt-task", "sync", "sync-options", "settings",
  ].map { key in
    let folder =
      ["detail", "shelf", "mobile", "search", "reader", "bookmarks"].contains(key)
      ? screens : "tool/showcase/frames"
    return (key, load("\(folder)/\(key).jpg"))
  })
func still(_ key: String) -> CGImage { stills[key]! }
// Trim status bars and unused margins for legible close-ups. Values use Flutter layout pixels.
func crop(_ key: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGImage {
  still(key).cropping(to: CGRect(x: x * 2, y: y * 2, width: w * 2, height: h * 2))!
}
let page = crop("desktop", 212, 0, 600, 900)
let panel = crop("desktop", 239, 382, 559, 462)
let editor = crop("editor", 14, 95, 996, 710)
let selection = crop("selection", 212, 0, 600, 900)
let result = crop("search", 0, 0, 390, 332)
let album = crop("album", 0, 0, 390, 447)
let ai = crop("organize", 0, 160, 390, 674)
let remote = crop("sources", 0, 0, 480, 630)
let btFind = crop("bt-search", 0, 0, 480, 300)
let btTask = crop("bt-task", 0, 0, 480, 520)
let syncChoices = crop("sync-options", 0, 362, 390, 479)

let coral = 0xff6356
let sky = 0x83caff
let sea = 0x175eae

let fist = crop("desktop", 243, 75, 195, 274)
let hand = crop("desktop", 457, 12, 337, 344)
let action = crop("desktop", 239, 382, 559, 285)
let jacket = crop("spread", 600, 0, 600, 900)
let shelfBooks = (0..<8).map { crop("shelf", 256 + Double($0) * 180, 379, 162, 233) }

// The panels become the ink of the wordmark as the camera pulls out.
let wordmark: CGPath = {
  let font = NSFont.systemFont(ofSize: 248, weight: .heavy)
  let line = CTLineCreateWithAttributedString(
    NSAttributedString(
      string: "Comic Reader", attributes: [.font: font, .kern: -9]))
  let path = CGMutablePath()
  for run in CTLineGetGlyphRuns(line) as! [CTRun] {
    let count = CTRunGetGlyphCount(run)
    var glyphs = [CGGlyph](repeating: 0, count: count)
    var positions = [CGPoint](repeating: .zero, count: count)
    CTRunGetGlyphs(run, CFRange(), &glyphs)
    CTRunGetPositions(run, CFRange(), &positions)
    for i in glyphs.indices {
      if let glyph = CTFontCreatePathForGlyph(font, glyphs[i], nil) {
        path.addPath(glyph, transform: CGAffineTransform(translationX: positions[i].x, y: 0))
      }
    }
  }
  return path
}()

func prologue(_ t: Double) {
  let split = travel(t, 0.24, 0.65)
  let x = 1920 - 860 * split
  let y = 1080 - 522 * split
  box(rect(0, 0, 1920, 1080), ink)
  func strip(
    _ image: CGImage, _ left: Double, _ top: Double, _ w: Double, _ h: Double,
    _ zoom: Double, _ offset: Double = 0
  ) {
    guard w > 0, h > 0 else { return }
    scoped {
      canvas.clip(to: rect(left, top, w, h))
      let size = max(w, h * Double(image.width) / Double(image.height)) * zoom
      focus(image, left + w * 0.5 + offset, top + h * 0.5, size, 0, false)
    }
  }
  strip(action, 0, 0, x, y, 1.64 - 0.48 * ease(t / 1.3), 72 * (1 - ease(t / 0.9)))
  let middle = 590 * travel(t, 0.54, 0.52)
  strip(fist, 0, y + 14, x - middle, 1066 - y, 1.38 - 0.16 * split)
  strip(hand, x - middle + 14, y + 14, middle - 14, 1066 - y, 1.52 - 0.22 * split)
  strip(covers[0], x + 14, 0, 1906 - x, 1080, 1.28 - 0.12 * t / 2)
  if t <= 1.03 { return }
  let pull = ease((t - 1.03) / 0.99)
  let bounds = wordmark.boundingBoxOfPath
  let scale = 1 + 3.4 * (1 - pull)
  var transform = CGAffineTransform(translationX: 960, y: 540 + 204 * travel(t, 1.88, 0.76))
    .scaledBy(x: scale, y: scale).translatedBy(x: -bounds.midX, y: -bounds.midY)
  let mark = wordmark.copy(using: &transform)!
  scoped {
    canvas.addRect(rect(0, 0, 1920, 1080))
    canvas.addPath(mark)
    canvas.clip(using: .evenOdd)
    canvas.setAlpha(smooth((t - 1.03) / 0.23))
    box(rect(0, 0, 1920, 1080), 0x090c12)
  }
  scoped {
    canvas.addPath(mark)
    canvas.clip()
    let fill = travel(t, 1.57, 0.73) * 2400
    gradient(rect(fill - 480, 0, 480, 1080), [.white, color(sky), .clear])
    if fill > 480 { box(rect(0, 0, fill - 479, 1080), white) }
  }
}

// Keep the book IDs and positions from the Flutter shelf. The same eight covers
// fly through the title shot and land exactly on their own tiles.
func bookArrival(_ t: Double, _ i: Int) -> Double {
  travel(t, 3.47 + Double(i) * 0.065, 0.98)
}
func intro(_ t: Double) {
  if t < 2.32 {
    prologue(t)
  } else {
    box(rect(0, 0, 1920, 1080), 0x090c12)
    scoped {
      let center = wordmark.boundingBoxOfPath
      canvas.translateBy(x: 960 - center.midX, y: 540 + 204 * travel(t, 1.88, 0.76) - center.midY)
      canvas.addPath(wordmark)
      canvas.setFillColor(NSColor.white.cgColor)
      canvas.fillPath()
    }
  }
  guard t > 1.78 else { return }
  caption(
    t - 2.26,
    localized(
      "本地优先的开源漫画阅读器", "An open-source comic reader that puts local files first",
      "ローカルで楽しむオープンソースの漫画リーダー"), 960, 485, 47, 0xbecada, true)
  let dock = travel(t, 3.67, 0.88)
  if dock > 0 {
    scoped {
      canvas.clip(to: rect(0, 0, 1920, 1080 * unit(dock * 1.38)))
      backdrop(false, 0xcddffa, 1000, 780)
      focus(still("shelf"), 960, 605, 1740, 28)
      box(rect(349, 634, 1444, 236), 0xf9fafa)
      for i in 0..<8 where bookArrival(t, i) == 1 {
        draw(
          shelfBooks[i], 960 + (256 + Double(i) * 180 - 860) * 1740 / 1720, 634.34,
          162 * 1740 / 1720)
      }
    }
    reveal(
      t - 4.04, localized("你的漫画，你的书架。", "Your comics. Your shelf.", "自分だけの本棚に。"), 960, 66, 91, ink,
      true)
  }
  for i in [0, 7, 1, 6, 2, 5, 3, 4] {
    let d = Double(i) - 3.5
    let enter = ease((t - 1.82 - 0.045 * abs(d)) / 1.06)
    let land = bookArrival(t, i)
    guard enter > 0 && land < 1 else { continue }
    let drift = 95 * (3.25 - t)
    let x = mix(
      960 + d * (276 + 128 * (1 - enter)) + drift,
      960 + (337 + 180 * Double(i) - 860) * 1740 / 1720, land)
    let y =
      mix(
        866 + 21 * d * d + 835 * (1 - enter) - 28 * (t - 3),
        605 + 145.5 * 1740 / 1720, land) - 174 * sin(land * .pi)
    let w = mix(300 - 12 * abs(d), 162 * 1740 / 1720, land)
    stage(x, y, 1, d * 0.074 * (1 - land)) {
      focus(shelfBooks[i], 960, 540, w, 18, false)
    }
  }
}
func library(_ t: Double) {
  if t < 1 {
    intro(t + 4)
    return
  }
  let mobile = travel(t, 2.6, 1.04)
  let push = travel(t, 4.64, 1.36)
  backdrop(false, 0xcddffa, 1000, 780)
  let w = 1740 - 380 * mobile
  let x = 960 - 188 * mobile
  stage(960 - push * 645, 540, 1, 0) {
    reveal(
      t + 0.15, localized("你的漫画，你的书架。", "Your comics. Your shelf.", "自分だけの本棚に。"),
      960 - 150 * mobile, 66 - 250 * push, 91, ink, true)
    focus(still("shelf"), x - 950 * push, 605 - 24 * mobile, w, 28)
    caption(
      t - 1,
      localized(
        "图片目录      PDF      ZIP / CBZ      TAR / CBT",
        "Image folders      PDF      ZIP / CBZ      TAR / CBT",
        "画像フォルダ      PDF      ZIP / CBZ      TAR / CBT"), x, 985 - 68 * mobile + 280 * push, 35,
      gray, true
    )
    let tx = x + (459 - 860) * w / 1720
    let ty = 605 - 24 * mobile + (258 - 350) * w / 1720
    let move = travel(t, 1.06, 0.84)
    fade((1 - mobile) * smooth((t - 1.06) / 0.32)) {
      pointer(tx + 380 * (1 - move), ty + 150 * (1 - move))
    }
    spotlight(tx, ty, w * 0.066, w * 0.023, (t - 1.79) / 0.83, 0xed2641)
    if mobile > 0 {
      stage(2180 - 650 * mobile, 590 - 8 * t, 1 + 0.29 * push, 0.24 * (1 - mobile)) {
        device("mobile", 960, 540, 366)
        tap(t - 3.98, 932, 281)
        scoped {
          let r = 770 * travel(t, 4.69, 1.25)
          canvas.clip(to: rect(777, 144, 366, 792))
          canvas.addEllipse(in: rect(932 - r, 281 - r, 2 * r, 2 * r))
          canvas.clip()
          // Resume the saved position. The sample starts on the bookmarked page.
          box(rect(777, 144, 366, 792), 0x101114, 30)
          focus(covers[0], 960, 540, 366, 0, false)
          text("375 / 848", 1062, 897, 13, 0xd7d8db, .medium)
        }
      }
    }
  }
}

func modes(_ t: Double) {
  let open = travel(t, 1.58, 0.96)
  let follow = travel(t, 4.73, 1.27)
  let turn = travel(t, 2.34, 1.28)
  let left = 960 + 472 * (1 - open) - 282 * (1 - turn)
  let w = 448 + 116 * open + 144 * follow - 84 * sin(turn * .pi)
  let cy = 540 + 66 * open - 160 * follow
  backdrop(true, 0x1c2c44, 1430 - 470 * open, 530)
  if open < 1 {
    stage(960 - open * 1230, 540) {
      heading(
        t, localized("连续滚动，", "Scroll or", "スクロールも、"),
        localized("或一页页翻。", "turn pages.", "ページめくりも。"),
        localized("从左往右，从右往左，随时切换。", "Switch reading direction anytime.", "左右どちらからでも読めます。"), true,
        132, sky)
    }
    let fan = settle(t / 1.1)
    stage(885 + 291 * fan - open * 1640, 551 + 32 * (1 - fan), 1, -0.095 * fan) {
      device("settings", 960, 540, 385)
    }
    stage(885 + 658 * fan + open * 840, 542 - 10 * fan, 1.16 - 0.16 * fan, 0.07 * fan) {
      device("reader", 960, 540, 408)
      let turn = travel(t, 0, 0.83)
      if turn < 1 {
        scoped {
          canvas.clip(to: rect(756, 229, 408, 622))
          focus(covers[0], 960 + turn * 408, 540, 408, 0, false)
          focus(page, 552 + turn * 408, 540, 408, 0, false)
        }
        fade(1 - turn) {
          box(rect(1070, 938, 85, 31), 0x101114)
          text("375 / 848", 1071, 942, 14, 0xd7d8db, .medium)
        }
      }
    }
  }
  if open <= 0 { return }
  reveal(
    t - 1.93, localized("横过来，双页一起看。", "Turn sideways for a two-page spread.", "横向きで見開きに。"), 960,
    42 - 240 * follow, 80, white, true)

  stage(960 + 1040 * (1 - open) + 838 * follow, 540, 1, 0.2 * (1 - open)) {
    draw(jacket, left + 184 * follow, cy - w * 0.75, w)
    turnPage(covers[0], page, left, cy, w, turn)
    if turn == 1 {
      // The gutter shadow softens as the camera moves onto the left page.
      let shade = NSColor.black.withAlphaComponent(0.22 * (1 - follow))
      gradient(rect(left - 63, cy - w * 0.75, 126, w * 1.5), [.clear, shade, .clear])
    }
  }
}

func drag(_ t: Double) {
  let release = travel(t, 3.02, 0.81)
  let save = travel(t, 5.4, 0.6)
  backdrop(true, 0x1c2c44, 960 + 365 * ease(t), 530)
  let w = 708.0
  let x = 1090.0
  let y = -85.0
  let a = x + w * 27 / 600
  let b = y + w * 382 / 600
  let pw = 559 * w / 600
  let ph = 462 * w / 600
  let zoom = 1 - 0.08 * travel(t, 4.78, 0.61)
  let ew = 1320 * zoom
  let ex = 960 - ew / 2
  let ey = 540 - ew * 355 / 996
  if release < 1 {
    stage(960 - 980 * release, 540) {
      heading(
        t, localized("按住右键，", "Right-drag", "右ドラッグで"),
        localized("框住这一格。", "to save a panel.", "コマを保存。"),
        localized("手机上双击后拖动，也能框选。", "On mobile, double-tap and drag.", "スマホはダブルタップしてドラッグ。"), true,
        145, coral)
    }
    let p = smooth((t - 0.94) / 2.07)
    let dx = pw * p
    let dy = ph * p
    fade(1 - release) {
      draw(page, x, y, w)
      if p > 0 {
        scoped {
          canvas.clip(to: rect(a - 4, b - 4, dx + 8, dy + 8))
          draw(selection, x, y, w)
        }
        canvas.setStrokeColor(NSColor.white.cgColor)
        canvas.setLineWidth(3)
        canvas.stroke(rect(a, b, dx, dy))
        for xx in [a, a + dx] {
          for yy in [b, b + dy] { disc(xx, yy, 6, white) }
        }
      }
      tap(t - 0.94, a, b, true)
      let reach = 1 - travel(t, 0, 0.94)
      pointer(a + dx + 414 * reach, b + dy - 196 * reach)
    }
  }
  guard release > 0 else { return }
  let px = ex + 338.5 * ew / 996
  let py = ey + 475 * ew / 996
  let start = ease((t - 3.48) / 0.46)
  if start > 0 && save < 1 {
    stage(960, 540 + 810 * (1 - start) + 860 * save, 1 - 0.15 * save) {
      draw(editor, ex, ey, ew, 22)
      if release < 1 || save > 0 {
        box(rect(px - ew * 0.17, py - ew * 0.14, ew * 0.34, ew * 0.28), 0x1a1c1e)
      }
      let line = unit((t - 3.95) / 0.8)
      if line < 1 {
        let pos = floor(line * 8) / 8
        box(
          rect(
            ex + (706 + 107 * pos) * ew / 996, ey + 220 * ew / 996,
            120 * (1 - pos) * ew / 996 + 6, 22 * ew / 996), 0x212529)
      }
      let sx = ex + 933 * ew / 996
      let sy = ey + 35 * ew / 996
      let reach = travel(t, 4.32, 1.02)
      pointer(sx - 258 * (1 - reach), sy + 309 * (1 - reach))
      tap(t - 5.38, sx, sy, true)
    }
  }
  if release < 1 || save > 0 {
    let k = sin(.pi * release)
    let centerX = mix(a + pw / 2, px, release) + (1240 - px) * save
    let centerY = mix(b + ph / 2, py, release) - 246 * k + (635 - py) * save
    stage(centerX, centerY, 1, -0.065 * k + 0.05 * sin(save * .pi)) {
      focus(
        panel, 960, 540, mix(pw, ew * 336 / 996, release) + 325 * k + (795 - ew * 336 / 996) * save,
        18 * (k + save), false)
    }
  }
}

// Start on the saved panel, reveal the whole detail view, then push in on its masonry.
func saved(_ t: Double) {
  backdrop(true, 0x2a2140, 1350, 510)
  let enter = travel(t, 0, 0.78)
  let zoom = travel(t, 1.74, 1.13)
  let width = 1770 + 1080 * zoom
  let scale = width / 1860
  let cx = 960 - 472 * zoom
  let cy = 540 - 122 * zoom
  fade(enter) {
    focus(still("detail"), cx, cy + 100 * (1 - enter), width, 23)
  }
  if enter < 1 {
    let x = cx + (782 - 930) * scale
    let y = cy + (468 - 512) * scale
    focus(panel, mix(1240, x, enter), mix(635, y, enter), mix(795, 148 * scale, enter), 14)
  }
  disc(960, 540, 1140 * travel(t, 3.64, 0.36), 0xc8ecf4)
}

let picker = crop("picker", 70, 46, 265, 386)
let matches = crop("blue", 0, 0, 390, 400)
let samples = [0xf45756, 0xff9947, 0xffd246, 0x4db293, 0xc8ecf4, 0x975bd7]

func colours(_ t: Double) {
  let choose = travel(t, 0, 0.96)
  let match = travel(t, 2.68, 0.96)
  let pull = travel(t, 4.52, 1.38)
  backdrop(false, 0xb5d8ff, 1150, 520)
  heading(
    t - 0.32, localized("记得那片蓝？", "That blue sky?", "あの青、覚えてる？"),
    localized("按颜色找图。", "Find it by color.", "色で探そう。"),
    localized("选一种颜色，找回相似的画面。", "Pick a color to find similar scenes.", "色を選ぶと、似た色の場面が見つかります。"),
    false, 142, sea)
  let x = 1380.0
  let y = 540.0
  let w = 718.0
  if match < 1 {
    stage(x + 840 * (1 - choose), y, 0.9 + 0.1 * choose, (1 - choose) * 0.23) {
      focus(picker, 960, 540, 578, 25)
      tap(t - 1.2, 1052, 270, true)
      let drag = travel(t, 1.54, 0.78)
      let slider = 1000.0 - 180 * (1 - drag)
      if drag < 1 {
        box(rect(794, 881, 346, 38), white)
        box(rect(794, 898, 346, 6), 0xe7e8ee, 3)
        box(rect(794, 898, slider - 794, 6), 0xee2039, 3)
        disc(slider, 901, 17, 0xee2039)
        disc(slider, 901, 13, white)
        box(rect(1163, 879, 75, 41), white)
        text("\(Int(8 + 52 * drag))%", 1166, 883, 25, gray, .regular)
      }
    }
  }
  if match > 0 {
    scoped {
      let r = 660 * match
      canvas.addEllipse(in: rect(x - r, y - r, r * 2, r * 2))
      canvas.clip()
      focus(matches, x, y, w, 32)
    }
  }
  for (i, c) in samples.enumerated() where i != 4 {
    let pop = settle((t - 0.36 - 0.064 * Double(i)) / 0.71)
    disc(191 + Double(i) * 99, 820, 34 * pop, c)
  }
  let bx = mix(960, 587, choose)
  let by = mix(540, 820, choose)
  if choose == 1 { disc(bx, by, 55, white) }
  disc(bx, by, mix(1140, 44, choose) + 7 * sin(match * .pi), samples[4])
  tap(t - 3.2, bx, by, true)
  if match > 0 && match < 1 {
    let u = smooth(match)
    disc(mix(bx, x, u), mix(by, y, u) - 288 * sin(u * .pi), 51 * sin(u * .pi), samples[4])
  }
  let ix = x - 92.5 * w / 390
  let iy = y - 18 * w / 390
  spotlight(ix, iy, 326, 484, (t - 3.67) / 0.92, sea)
  if pull > 0 {
    // Track the selected thumbnail down to its last panel, filling the entire frame.
    let pw = mix(173 * w / 390, 2020, pull)
    let cx = mix(ix, 960, pull)
    let cy = mix(iy, 540 - 0.439 * 2020, pull)
    focus(page, cx, cy, pw, 16 * (1 - pull), false)
  }
}

func dialogue(_ t: Double) {
  let shrink = travel(t, 0.37, 1.10)
  let jump = travel(t, 2.46, 0.95)
  let quote = travel(t, 4.31, 1.08)
  let x = 574 - 110 * jump
  let w = 885 - 167 * jump
  let y = 540.0
  let tx = x - w * 0.221
  let ty = y + w * 0.18
  backdrop(false, 0xfde7cd, 835, 538)
  if quote < 1 {
    stage(x - 1090 * quote, y, 0.87 + 0.13 * shrink) {
      focus(result, 960, 540, w, 30)
      spotlight(960 - w * 0.23, 540 + w * 0.18, w * 0.48, 123, t - 1.54, sea)
      tap(t - 2.46, 960 - w * 0.221, 540 + w * 0.18)
    }
  }
  if jump < 1 {
    stage(960 + 1130 * ease(jump / 0.7), 540) {
      heading(
        t - 0.69, localized("搜一句台词，", "Find a line.", "セリフ検索で"),
        localized("直达原页。", "Jump to its page.", "そのページへ。"),
        localized("输入「骨折」，点中已识别的对白。", "Search “骨折” and tap the OCR match.", "「骨折」で検索し、OCRの結果をタップ。"),
        false, 1120, sea)
    }
  }
  if shrink < 1 {
    let pw = mix(2020, w * 0.49, shrink)
    let cx = mix(960, tx, shrink)
    let cy = mix(540 - 0.439 * 2020, ty - 0.439 * w * 0.49, shrink)
    scoped {
      let mask = CGRect(
        x: cx - pw / 2, y: 1080 - cy - pw * 0.75,
        width: pw, height: pw * 0.613)
      canvas.addPath(
        CGPath(
          roundedRect: mask, cornerWidth: 26 * shrink,
          cornerHeight: 26 * shrink, transform: nil))
      canvas.clip()
      fade(1 - smooth((shrink - 0.72) / 0.28)) { focus(page, cx, cy, pw, 0, false) }
    }
  }
  guard jump > 0 else { return }
  let rx = 1400.0 + 400 * quote
  if quote < 1 {
    caption(
      t - 3.17, localized("第 375 页", "Page 375", "375ページ"), 970, 509 + 680 * quote, 46, sea, true)
    // Grow the device around the hit, keeping one copy of the page in view.
    let frameIn = travel(t, 3.07, 0.34)
    if frameIn > 0 {
      stage(rx, 540, frameIn) {
        device("reader", 960, 540, 434)
        if jump < 1 { box(rect(743, 214, 434, 652), 0x101114) }
      }
    }
  }
  let pw = mix(57, 434, jump)
  if jump < 1 {
    let flight = travel(t, 2.46, 0.71)
    let px = mix(x - 155 * w / 390, rx, flight)
    let py = mix(ty, 540, flight) - 160 * sin(flight * .pi)
    focus(page, px, py, pw, 5, false)
  } else {
    spotlight(rx + 20, 273, 98, 117, (t - 3.32) / 1.2, sea)
    if quote > 0 {
      let width = mix(422, 1410, quote)
      focus(panel, mix(rx, 960, quote), mix(731, 540, quote), width, 32 * quote, true)
    }
  }
}

let portraits = (0..<6).map { i in
  crop("album", [16, 140, 263][i % 3], i < 3 ? 118 : 297, 111, 111)
}

func portraitExit(_ t: Double) -> Double { travel(t, 3.64, 1.07) }

func people(_ t: Double) {
  let pull = travel(t, 0, 0.83)
  let group = travel(t, 1.06, 1.30)
  let exit = portraitExit(t)
  backdrop(false, 0xffdcd5, 1300, 520)
  stage(960, 540 - 1130 * exit) {
    if group > 0 {
      stage(960 - 980 * (1 - group), 540) {
        heading(
          t - 1.03, localized("只记得主角？", "Know the face?", "顔が浮かんだら"),
          localized("打开角色相册。", "Open the album.", "キャラ別アルバムへ。"),
          localized(
            "本机识别出场画面，分组可手动调整。", "Faces grouped on device. Edit anytime.", "端末で顔を認識。分類は手動で調整できます。"),
          false, 124, 0xc43b36)
        caption(
          t - 1.82,
          localized("演示相册  ·  预置角色分组", "Demo album  ·  Preset groups", "デモ用アルバム  ·  分類済み"), 127,
          941, 27, gray)
      }
      let enter = travel(t, 1.32, 0.76)
      stage(1408, 540 + (1 - enter) * 1090) {
        focus(album, 960, 540, 732, 32)
      }
    }
    for i in (0..<6).reversed() {
      let d = Double(i) - 2.5
      let align = travel(t, 1.03 + Double(i) * 0.09, 1.03)
      if align == 1 { continue }
      let targetX = 1408 + (Double(i % 3) - 1) * 232
      let targetY = 540 + (i < 3 ? -50 : 129) * 732.0 / 390
      let land = settle((t - Double(i) * 0.07) / 0.91)
      let x = mix(960 + d * 300, targetX, align)
      let y = mix(525 + 28 * d * d + 934 * (1 - land), targetY, align)
      stage(x, y, 1, d * 0.097 * (1 - align)) {
        focus(portraits[i], 960, 540, mix(269, 208, align), 26, true)
      }
    }
    if pull < 1 {
      stage(960 + 1710 * pull, 540 - 75 * pull, 1, 0.14 * pull) {
        focus(panel, 960, 540, 1410, 32, true)
      }
    }
    spotlight(1176, 446, 214, 214, (t - 2.49) / 0.93, 0xc43b36)
  }
}

func organize(_ t: Double) {
  let slide = travel(t, 1.15, 1.30)
  let depart = travel(t, 3.77, 0.56)
  backdrop(false, 0xd7e5ff, 540, 510)
  let x = 509.0
  let w = 728.0
  let y = 119 - 391 * slide + 1079 * (1 - ease(t / 1.03))
  stage(960 - depart * 1490, 540) {
    draw(ai, x - w / 2, y, w, 30, true)
    tap(t - 1.01, x - 124 * w / 390, y + 200 * w / 390)
    for j in 0...3 {
      spotlight(
        x, y + (385 + 77 * Double(j)) * w / 390, 670, 128, (t - 1.94 - Double(j) * 0.32) / 0.83, sea
      )
    }
  }
  stage(960 + 1100 * depart, 540) {
    heading(
      t, localized("让 AI 读书名，", "AI suggests", "AIが書名から"),
      localized("推荐分组和标签。", "groups and tags.", "分類とタグを提案。"),
      localized(
        "自配模型接口，先预览，再决定是否应用。", "Use your model. Review before applying.", "自分のモデルを接続し、適用前に確認。"),
      false, 964, sea)
    caption(
      t - 0.69,
      localized(
        "模拟建议  ·  仅发送公开漫画书名和批次编号", "Demo  ·  Only public titles and batch IDs are sent",
        "提案はデモ  ·  公開作品の書名とバッチIDのみ送信"), 970, 941, 28, gray)
    for (i, id) in [1, 4, 6].enumerated() {
      let k = settle((t - 1.58 - Double(i) * 0.23) / 1.14)
      let d = Double(i) - 1
      stage(1163 + 102 * d * k, 181 + 8 * abs(d), k, 0.13 * d) {
        focus(covers[id], 960, 540, 144, 9, true)
      }
    }
  }
}

let onlineTiles = (0..<6).map { i in
  crop("online", [16, 169, 322][i % 3], i < 3 ? 208 : 517, 141, 192)
}

func online(_ t: Double) {
  let assemble = travel(t, 1.96, 1.46)
  let select = travel(t, 5.21, 0.79)
  let cx = 534.0
  let cy = 544.0
  let factor = 535.0 / 480
  backdrop(true, 0x1b3b61, 960 - 450 * assemble, 500)
  if assemble < 1 {
    // Two banks of books move past the lens in opposite directions. Depth
    // controls spacing, apparent size and speed across the frame.
    stage(960, 540 - 1140 * assemble, 1 + 0.26 * assemble) {
      reveal(t, localized("在线找书。", "Find comics online.", "オンラインで探す。"), 960, 420, 164, white, true)
    }
  }
  if assemble > 0 {
    stage(960 + (1 - assemble) * 1024, 540) {
      heading(
        t - 2.03, localized("输入一次，", "One search.", "一度の検索で"),
        localized("多源同时搜。", "Many sources.", "複数の配信元へ。"),
        localized(
          "按来源查看结果，点封面打开目录。", "Tap a cover to see the chapter list.", "配信元ごとに表示。表紙を押すと目次へ。"), true,
        989, sky)
      caption(
        t - 2.81,
        localized("模拟书目  ·  演示来源分组", "Demo catalog  ·  Grouped by source", "デモ用書目  ·  配信元別に表示"),
        992, 940, 27, 0xbfcadc)
    }
    let land = travel(t, 2.33, 0.95)
    if land > 0 {
      stage(cx, cy + (1 - land) * 1180, 0.89 + 0.11 * land) {
        device("online", 960, 540, factor * 480)
      }
    }
  }
  for row in 0...1 {
    for col in -2...4 {
      let i = row * 3 + col
      let axis = row == 0 ? 1.0 : -1.0
      let lead = Double(col - 1) * 0.069
      let u = travel(t, 1.85 + lead * axis + Double(row) * 0.16, 1.50)
      if u == 1 { continue }
      let d = Double(col - 1) + axis * (1.15 - 0.91 * t)
      let depth = 1 / (1 + 0.075 * d * d)
      let middle = (0...2).contains(col)
      let x = mix(960 + 611 * d * sqrt(depth), cx + Double(col - 1) * 153 * factor, u)
      let y = mix(540 - axis * (570 + 44 * abs(d)), cy + (row == 0 ? -118 : 191) * factor, u)
      let width = mix(536 * depth, 141 * factor, u) * (middle ? 1 : 1 - u)
      if width < 1 || x + width < 0 || x - width > 1920 { continue }
      stage(x, y, 1, axis * (0.13 + 0.054 * d) * (1 - u)) {
        focus(onlineTiles[(i + 6) % 6], 960, 540, width, min(22, width * 0.064), false)
      }
    }
  }
  let x = cx - 153.5 * factor
  let y = cy - 118 * factor
  if t > 3.6 {
    spotlight(cx, cy - 118 * factor, 510, 230, (t - 3.66) / 0.67, sky)
    spotlight(cx, cy + 191 * factor, 510, 230, (t - 4.20) / 0.68, sky)
    tap(t - 5.21, x, y, true)
  }
  if select > 0 {
    let radius = 1790 * select
    scoped {
      canvas.addEllipse(in: rect(x - radius, y - radius, 2 * radius, 2 * radius))
      canvas.clip()
      backdrop(false, 0xffdad1, 1350, 560)
    }
    stage(
      mix(x, 1362, select), mix(y, 524, select) - 233 * sin(.pi * select), 1,
      0.13 * sin(.pi * select)
    ) {
      focus(covers[0], 960, 540, mix(157, 565, select), 22, true)
    }
  }
}

let chapters = crop("chapters", 0, 0, 480, 637)
let download = crop("download", 0, 0, 480, 637)

func downloadExit(_ t: Double) -> Double { travel(t, 5.77, 0.61) }

func downloads(_ t: Double) {
  let dock = travel(t, 0, 0.87)
  let edit = travel(t, 2.17, 0.61)
  let finish = downloadExit(t)
  let scale = 700.0 / 480
  let x = 1038.0
  let y = 76 - 24 * edit
  backdrop(false, 0xffdad1, 1350, 560)
  stage(960, 540 - finish * 1190) {
    stage(960, 540 + 1080 * (1 - dock)) {
      draw(edit < 0.5 ? chapters : download, x, y, 700, 36, true)
      if edit < 0.5 {
        spotlight(x + 194 * scale, y + 228 * scale, 135, 58, (t - 0.88) / 0.91, 0xdd1b3b)
        tap(t - 1, x + 194 * scale, y + 228 * scale)
        tap(t - 2.17, x + 363 * scale, y + 300 * scale)
      } else {
        // Expose the two captured selections in the order the taps arrive.
        for i in 0...1 {
          let at = 2.90 + Double(i) * 0.55
          let p = travel(t, at - 0.05, 0.27)
          let top = 364 + Double(i) * 57
          if p < 1 {
            scoped {
              let row = rect(x + 15 * scale, y + top * scale, 450 * scale, 57 * scale)
              canvas.clip(to: row)
              draw(chapters, x, y + 36 * scale, 700)
              draw(
                crop("download", 409, 481, 48, 51), x + 409 * scale, y + (top + 3) * scale,
                48 * scale)
              canvas.clip(
                to: rect(row.maxX - row.width * p, y + top * scale, row.width * p, 57 * scale))
              draw(download, x, y, 700)
            }
          }
          tap(t - at, x + 434 * scale, y + (top + 29) * scale)
        }
        if t < 3.49 {
          box(rect(x + 380 * scale, y + 54 * scale, 88 * scale, 42 * scale), 0xf5f6fa)
          box(
            rect(x + 383 * scale, y + 58 * scale, 81 * scale, 36 * scale),
            t < 2.93 ? 0xec96a4 : 0xe41d32, 11)
          text(
            t < 2.93
              ? localized("下载 0 章", "Download (0)", "0話を保存")
              : localized("下载 1 章", "Download (1)", "1話を保存"), x + 423 * scale, y + 65 * scale,
            language == .en ? 17 : 20, white, .medium,
            true)
        }
        spotlight(x + 423 * scale, y + 76 * scale, 121, 55, (t - 4.27) / 1.05, 0xdd1b3b)
        tap(t - 4.95, x + 423 * scale, y + 76 * scale)
      }
    }
    if dock < 1 {
      focus(
        covers[0], mix(1362, x + 74 * scale, dock), mix(524, y + 137 * scale, dock),
        mix(565, 84 * scale, dock), 18, true)
    }
    if edit < 1 {
      stage(960 - edit * 990, 540) {
        heading(
          t, localized("加入追更，", "Follow a series.", "作品をフォロー。"),
          localized("新章一目了然。", "See what’s new.", "新着話をチェック。"),
          localized(
            "在「我的追更」中检查最新章节。", "Check for new chapters in Following.", "フォロー一覧で最新話を確認できます。"), false,
          142, 0xc9324c)
      }
    }
    if edit > 0.42 {
      heading(
        t - 2.51, localized("选好章节，", "Pick chapters.", "好きな話を選んで"),
        localized("留到离线读。", "Read offline.", "オフラインで読む。"),
        localized(
          "整章下载完成后，断网也能看。", "Download full chapters to read offline.", "ダウンロード後は通信なしで読めます。"), false,
        142, 0xc9324c)
    }
    caption(
      t - 0.6,
      localized("演示书目  ·  模拟章节目录", "Demo catalog  ·  Sample chapters", "デモ用書目  ·  サンプルの目次"), 142,
      940, 27, gray)
  }
}

func servers(_ t: Double) {
  let back = travel(t, 2.21, 1.18)
  backdrop(false, 0xcedefa, 1420 - 130 * back, 560)
  let w = 930 - 250 * back
  let x = 1394 + 13 * back
  let y = 776 - 237 * back + 980 * (1 - ease(t / 0.88))
  reveal(
    t, localized("接入你的书库。", "Link your library.", "自分の書庫と連携。"), 132, 157, language == .zh ? 92 : 82,
    ink)
  let names = ["Komga", "Kavita", "WebDAV"]
  for (i, name) in names.enumerated() {
    let start = 0.38 + Double(i) * 0.46
    let beat = sin(.pi * unit((t - start) / 0.69))
    reveal(t - start, name, 140 + 33 * beat, 342 + 127 * Double(i), 103, sea)
  }
  caption(
    t - 1.86,
    localized("导入订阅，管理自定义漫画源。", "Import and manage custom sources.", "購読リストを読み込み、配信元を管理。"), 142,
    826, 39, gray)
  scoped {
    canvas.clip(to: rect(860, 0, 1060, 1080))
    focus(remote, x, y, w)
  }
  for j in 0...2 {
    let cx = x + (Double(j) - 1) * 139 * w / 480
    spotlight(
      cx, y - 181 * w / 480, 134 * w / 480, 32 * w / 480,
      (t - 0.46 - Double(j) * 0.46) / 0.63, sea)
  }
}

func torrents(_ t: Double) {
  let choose = travel(t, 2.46, 0.89)
  let ready = travel(t, 5.54, 0.81)
  let read = travel(t, 8.30, 1.10)
  let progress = travel(t, 5.80, 0.99)
  backdrop(true, 0x162d49, 950 + 460 * choose, 520)
  if choose < 1 {
    stage(960 - 2100 * choose, 540, 1 - 0.13 * choose, -0.07 * choose) {
      reveal(
        t, localized("连接 qBittorrent", "Connect to qBittorrent", "qBittorrentと連携"), 960, 74, 98,
        white, true)
      caption(
        t - 0.27,
        localized(
          "用插件搜索 BT 资源，或粘贴磁力链接、打开种子文件。",
          "Search with plugins, paste a magnet link or open a torrent file.",
          "プラグインで検索するか、マグネットリンクやトレントファイルを開きます。"), 960, 231, 39, 0xc7d3df, true)
      let w = 904.0
      let y = 626 + 865 * (1 - ease(t / 0.88))
      focus(btFind, 960, y, w, 29, false)
      let sr = w / 480
      tap(t - 0.94, 960 + 191 * sr, y - 68 * sr)
      if t < 1.4 {
        scoped {
          let h = (1 - travel(t, 0.96, 0.44)) * 251
          canvas.clip(to: rect(510, y + 251 - h, 900, h + 25))
          canvas.addPath(
            CGPath(
              roundedRect: rect(508, y - 283, 904, 565), cornerWidth: 29, cornerHeight: 29,
              transform: nil))
          canvas.clip()
          box(rect(508, y - 1, 904, 277), 0xf8f9fa)
        }
      }
      spotlight(960, y + 141, 853, 110, (t - 1.36) / 1.27, sky)
      tap(t - 2.45, 960 + 185 * sr, y + 78 * sr)
    }
  }
  if choose > 0 && ready < 1 {
    stage(960 + 1880 * (1 - choose) - 1780 * ready, 540) {
      heading(
        t - 2.54, localized("只想看一卷？", "Just one volume?", "欲しい巻だけ"),
        localized("选它就好。", "Pick it.", "選んで保存。"),
        localized("先看所需空间，再交给下载器。", "Check disk space before downloading.", "空き容量を確認してからダウンロード。"),
        true, 137, sky)
      let w = 536.0
      let x = 1399.0
      let y = 540.0
      device("bt-select", x, y, w)
      let cx = x - 194 * w / 480
      let cy = y - 162 * w / 480
      tap(t - 3.8, cx, cy)
      spotlight(x, cy, 508, 60, (t - 3.46) / 1.23, 0xff4363)
      let go = y + 392 * w / 480
      spotlight(x, go, 196, 40, (t - 4.64) / 1.16, 0xff4363)
      tap(t - 5.5, x, go, true)
      let appear = settle((t - 3.6) / 0.93)
      stage(473, 201, appear) {
        text("01", 806, 442, 158, white, .heavy)
        text("/ 04", 996, 508, 69, sky, .medium)
      }
    }
  }
  if ready > 0 {
    let back = travel(t, 6.78, 0.70)
    let percentage = Int((progress * 62).rounded())
    let w = 834.0
    let x = 1400.0
    let y = 541.0
    stage(960 + 1010 * (1 - ready), 540 - 1140 * read) {
      focus(btTask, x, y, w, 30, false)
      let factor = w / 480
      if progress < 1 {
        // The task summary and the volume line in the still both end at 62%.
        for (px, py, background) in [(76.0, 376.0, 0xf7e9eb), (158.0, 468.0, 0xf8f9fa)] {
          let tx = x + (px - 240) * factor
          let ty = y + (py - 260) * factor
          box(rect(tx, ty - 8 * factor, 26 * factor, 15 * factor), background)
          text(
            "\(percentage)%", tx + 13 * factor, ty - 8.2 * factor, 11.6 * factor, 0x5d6470,
            .regular, true)
        }
        box(rect(x - 211 * factor, y + 133 * factor, 268 * factor, 3 * factor), 0xf7e9eb)
        box(rect(x - 211 * factor, y + 133 * factor, 265 * progress * factor, 2 * factor), 0xf82039)
      }
      spotlight(x + 173 * factor, y + 198 * factor, 134, 52, (t - 7.39) / 1.05, 0xdd1b3b)
      tap(t - 8.3, x + 173 * factor, y + 198 * factor)
    }
    if back < 1 {
      stage(960 - 1140 * ease(back), 540 + 931 * (1 - ready)) {
        text(localized("第 01 卷", "Vol. 01", "第01巻"), 144, 259, 56, white, .semibold)
        text("\(percentage)%", 122, 315, 265, 0x8ce6cd, .heavy)
        for i in 0..<32 {
          let f = unit(progress * 0.62 * 32 - Double(i))
          let height = 48 + 27 * sin(.pi * f)
          box(rect(147 + Double(i) * 23, 724 - height, 16, height), f > 0 ? 0x8ce6cd : 0x233044, 7)
        }
      }
    }
    if back > 0 {
      stage(960 - 1230 * read, 540) {
        heading(
          t - 7.11, localized("首张下好，", "First page ready?", "最初の画像から"),
          localized("边下边读。", "Start reading.", "すぐに読める。"),
          localized(
            "仅限图片卷，逐张打开下载完整的图片。", "Image volumes only. Open completed files.",
            "画像形式の巻のみ。取得済みの画像から表示。"), true, 129, 0x8ce6cd)
      }
    }
    if read > 0 {
      let w = mix(102, 1536, read)
      let tx = mix(1697, 960, read)
      let ty = mix(885, 516, read) - 123 * sin(read * .pi)
      scoped {
        let bounds = rect(tx - w / 2, ty - w * 252 / 988, w, w * 504 / 988)
        canvas.addPath(
          CGPath(roundedRect: bounds, cornerWidth: 27, cornerHeight: 27, transform: nil))
        canvas.clip()
        focus(action, tx, ty, w * (1 + 0.22 * (1 - read)), 0, false)
      }
    }
  }
  caption(
    t - 0.38,
    localized(
      "模拟下载器和索引数据  ·  仅使用有权访问的资源",
      "Simulated downloads and index  ·  Use only content you have rights to access",
      "ダウンロードと索引はデモ  ·  利用権のあるコンテンツのみ使用"), 131, 967, 27, 0xbcc6d5)
}

let syncPanel = crop("sync", 0, 0, 390, 370)
func sync(_ t: Double) {
  let start = travel(t, 0, 0.80)
  let options = travel(t, 2.36, 1.07)
  let pair = travel(t, 4.88, 1.12)
  let finish = travel(t, 7.22, 0.78)
  backdrop(false, 0xc6dfff, 1344 - 704 * options, 540)
  if start < 1 {
    stage(960, 540 - 1208 * start) {
      canvas.clip(to: rect(0, 0, 1920, 1080))
      backdrop(true, 0x162d49, 1410, 520)
      focus(action, 960, 516, 1536, 27, false)
      text(
        localized(
          "模拟下载器和索引数据  ·  仅使用有权访问的资源",
          "Simulated downloads and index  ·  Use only content you have rights to access",
          "ダウンロードと索引はデモ  ·  利用権のあるコンテンツのみ使用"), 131, 967, 27, 0xbcc6d5, .medium)
    }
  }
  if options < 1 {
    stage(960 - 1092 * options, 540 + 1140 * (1 - start)) {
      heading(
        t - 0.19, localized("同一局域网，", "Same network?", "同じLANで"),
        localized("配对后同步。", "Pair and sync.", "ペアリングして同期。"),
        localized(
          "电脑和手机直接连接，无需中心服务器。", "Phone to computer. No server needed.", "スマホとPCを直接接続。サーバー不要。"),
        false, 122, sea)
      caption(
        t - 0.74, localized("模拟设备  ·  同步中心", "Demo devices  ·  Sync center", "デモ端末  ·  同期センター"),
        127, 940, 27, gray)
    }
    let x = 1400 - 888 * ease(options)
    let y = 540 + (1 - start) * 1120
    let w = 735.0
    scoped {
      canvas.clip(to: rect(0, 0, 1920, 1080 * (1 - options)))
      focus(syncPanel, x, y, w)
    }
    for i in 0...1 {
      let p = unit((t - 0.82 - Double(i) * 0.41) / 0.64)
      let sign = i == 0 ? 1.0 : -1.0
      let tx = x + (p - 0.5) * 230 * sign
      let ty = y - 136 - sign * 62 * sin(.pi * p)
      disc(tx, ty, 14 * sin(.pi * p), 0xfa2342)
    }
    tap(t - 2.36, x + 225, y - 296)
  }
  if options > 0 && pair < 1 {
    let x = 512.0
    let y = 540 + (1 - options) * 1020
    let w = 716.0
    stage(960, 540 - 1195 * pair) {
      focus(syncChoices, x, y, w)
      heading(
        t - 2.89, localized("双方勾选，", "Both devices.", "両端末で選んで"),
        localized("按需同步。", "You pick what syncs.", "必要なものだけ同期。"),
        localized("交换进度、书签，也能传漫画文件。", "Sync progress, bookmarks and files.", "進捗、しおり、漫画ファイルを同期。"),
        false, 971, sea)
      for (i, point) in [(91, 195), (278, 224), (91, 310)].enumerated() {
        spotlight(
          x + Double(point.0 - 195) * w / 390, y + (Double(point.1) - 239.5) * w / 390,
          299, 50, (t - 3.24 - Double(i) * 0.37) / 0.75, 0xe1243c)
      }
    }
  }
  if pair > 0 {
    let w = 1308.0
    let x = 748.0
    let phoneX = 1551.0
    stage(960, 540 + (1 - pair) * 1155, 1 - 0.14 * finish) {
      reveal(
        t - 5.28, localized("换个屏幕，继续读。", "New screen. Same page.", "別の端末で、続きから。"), 821,
        70 - 233 * finish, 94, ink, true)
      focus(still("shelf"), x - 1650 * finish, 610, w, 27)
      device("mobile", phoneX + 735 * finish, 580, 366)
      for j in 0...2 {
        let p = travel(t, 5.77 + Double(j) * 0.22, 1.2)
        guard p > 0 && p < 1 else { continue }
        let tx = mix(x + (337 + Double(j) * 180 - 860) * w / 1720, phoneX + Double(j - 1) * 115, p)
        let ty = mix(721, 523, p) - sin(p * .pi) * (173 + 34 * Double(j))
        stage(tx, ty, 1, 0.20 * sin(.pi * 2 * p)) {
          focus(covers[j], 960, 540, 108 + 87 * sin(p * .pi), 13, true)
        }
      }
    }
  }
  if finish > 0 { coda(t - 8) }
}

func coda(_ t: Double) {
  let gather = travel(t, -0.46, 0.96)
  if t >= 0 {
    backdrop(false, 0xffffff, 960, 428)
  } else if t > -0.36 {
    fade(travel(t, -0.36, 0.36)) { backdrop(false, 0xffffff, 960, 428) }
  }
  if gather < 1 {
    for i in [0, 7, 1, 6, 2, 5, 3, 4] {
      let d = Double(i) - 3.5
      let rise = travel(t, -0.79 + abs(d) * 0.035, 0.56)
      let x = 960 + d * 275 * (1 - gather)
      let y = mix(1570 - 991 * rise + 15 * d * d, 268, gather)
      stage(x, y, 1, d * (0.081 + 0.103 * sin(.pi * gather)) * (1 - gather)) {
        focus(covers[i], 960, 540, 322 - 186 * gather, 17, true)
      }
    }
  }
  let pop = settle((t + 0.09) / 0.82)
  if pop > 0 {
    stage(960, 268 + 98 * (1 - pop), pop, -0.29 * (1 - pop)) {
      focus(logo, 960, 540, 212, 47)
    }
  }
  reveal(t - 0.17, "Comic Reader", 960, 437, 150, ink, true, 0.025)
  caption(t - 0.51, "macOS     Windows     iOS     Android", 960, 658, 44, gray, true)
  caption(t - 0.72, "github.com/doweinide/comic-reader", 960, 810, 47, sea, true)
  caption(
    t - 0.79,
    localized(
      "Pepper & Carrot · David Revoy · CC BY 4.0（封一裁切）     Manga Rider 5 · Godai · CC BY-SA 4.0",
      "Pepper & Carrot · David Revoy · CC BY 4.0 (cover cropped)     Manga Rider 5 · Godai · CC BY-SA 4.0",
      "Pepper & Carrot · David Revoy · CC BY 4.0（表紙をトリミング）     Manga Rider 5 · Godai · CC BY-SA 4.0"
    ),
    960, 949, 28, gray, true)
  caption(
    t - 0.83,
    localized(
      "月刊マンガ・マン · 東京漫画新聞社     少女倶楽部 · 講談社     JOJO 的奇妙冒险 · 荒木飞吕彦／集英社",
      "月刊マンガ・マン · 東京漫画新聞社     少女倶楽部 · 講談社     JoJo’s Bizarre Adventure · Hirohiko Araki / Shueisha",
      "月刊マンガ・マン · 東京漫画新聞社     少女倶楽部 · 講談社     ジョジョの奇妙な冒険 · 荒木飛呂彦／集英社"),
    960, 996, 26, gray, true)
}

let scenes: [(Double) -> Void] = [
  intro, library, modes, drag, saved, colours, dialogue, people, organize, online, downloads,
  servers, torrents, sync, coda,
]

func frame(_ time: Double) {
  let i = cuts.lastIndex(where: { $0 <= time })!
  let t = time - cuts[i]
  // Continue the vertical camera moves across chapter boundaries.
  scenes[i](t)
  if cuts[i] == 42 && portraitExit(t + 4) < 1 {
    scoped {
      canvas.clip(to: rect(0, 0, 1920, 1080 - 1130 * portraitExit(t + 4)))
      people(t + 4)
    }
  }
  if cuts[i] == 58 && downloadExit(t + 6) < 1 {
    scoped {
      canvas.clip(to: rect(0, 0, 1920, 1080 - 1190 * downloadExit(t + 6)))
      downloads(t + 6)
    }
  }
}

// Chapter boundaries and picture cuts share a clock so seeking lands on the correct shot.
func writeChapters() throws {
  let titles = [
    "Comic Reader", localized("书架与续读", "Bookshelf and resume reading", "本棚と続きからの読書"),
    localized("单页、双页与连续滚动", "Single pages, spreads and scrolling", "単ページ・見開き・スクロール"),
    localized("右键框选", "Right-drag to select a panel", "右ドラッグで範囲選択"),
    localized("幻影之血 · 桌面分镜书签", "Phantom Blood · Desktop panel bookmarks", "ファントムブラッド · PCのコマしおり"),
    localized("按颜色找图", "Search by color", "色で検索"),
    localized("台词跳页", "Find a page by dialogue", "セリフでページ検索"),
    localized("角色相册", "Character albums", "キャラ別アルバム"),
    localized("AI 整理", "AI organization", "AIで整理"),
    localized("多源搜索", "Search across sources", "横断検索"),
    localized("追更与离线下载", "Follow series and download chapters", "フォローとオフライン保存"),
    localized("自建书库", "Self-hosted libraries", "自分の書庫"),
    localized(
      "BT 搜索、选卷与边下边读", "Torrent search, volume selection and reading while downloading",
      "トレント検索・巻の選択・ダウンロード中の閲覧"), localized("局域网同步", "Local network sync", "LAN同期"),
    localized("项目地址", "Project link", "プロジェクトURL"),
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
    if CommandLine.arguments.contains("--fps") {
      print(fps)
      return
    }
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
    if CommandLine.arguments.contains("--prepare") {
      try writeChapters()
      if language == .zh { try soundtrack(seconds: end) }
      return
    }
    for i in 0..<Int(end) * fps {
      autoreleasepool {
        frame(Double(i) / Double(fps))
        let bytes = Data(bytesNoCopy: canvas.data!, count: width * height * 4, deallocator: .none)
        FileHandle.standardOutput.write(bytes)
      }
    }
  }
}
