// Stereo score and close-up interaction sounds. 120 BPM, one bar every two seconds.
// All sources are oscillators or seeded noise, so the edit needs no audio assets.
import Foundation

func soundtrack(seconds: Double) throws {
  let rate = 48000
  let frames = Int(seconds * Double(rate))
  var mix = [Double](repeating: 0, count: frames * 2)
  var random: UInt32 = 701
  let tau = 2 * Double.pi
  func hz(_ note: Int) -> Double { 440 * pow(2, Double(note - 69) / 12) }
  func noise() -> Double {
    random = 1_664_525 &* random &+ 1_013_904_223
    return Double(random) / 2_147_483_648 - 1
  }
  func put(
    _ start: Double, _ length: Double, _ gain: Double, _ pan: Double = 0,
    _ sample: (Double) -> Double
  ) {
    let begin = Int(start * Double(rate))
    let end = min(frames, begin + Int(length * Double(rate)))
    guard begin < end else { return }
    let l = gain * sqrt(1 - pan)
    let r = gain * sqrt(1 + pan)
    for i in begin..<end {
      let t = Double(i - begin) / Double(rate)
      let wave = sample(t) * min(1, (length - t) * 90)
      mix[2 * i] += l * wave
      mix[2 * i + 1] += r * wave
    }
  }
  func glass(_ at: Double, _ key: Int, _ gain: Double, _ pan: Double) {
    let f = tau * hz(key)
    put(at, 1.65, gain, pan) { t in
      let p = f * t
      let note =
        sin(p + 1.4 * exp(-18 * t) * sin(2 * p)) + 0.26 * sin(p * 2.005) + 0.18 * sin(3.991 * p)
        * exp(-9 * t)
      return note * exp(-4.5 * t) * min(1, t * 320)
    }
  }
  func bass(_ at: Double, _ key: Int, _ length: Double) {
    let f = tau * hz(key)
    put(at, length, 0.17) { t in
      let p = f * t
      return (sin(p) + 0.33 * sin(2 * p) + 0.15 * sin(3 * p)) * min(1, t * 30) * exp(-2.4 * t)
    }
  }
  func hit(_ at: Double, _ v: Double) {
    put(at, 0.41, 0.42 * v) { t in
      let phase = tau * (51 * t + 2.85 * (1 - exp(-54 * t)))
      return sin(phase) * exp(-11 * t) + 0.16 * noise() * exp(-270 * t)
    }
  }
  func tick(_ at: Double, _ gain: Double, _ pan: Double, _ decay: Double) {
    var last = 0.0
    put(at, 0.24, gain, pan) { t in
      let s = noise()
      defer { last = s }
      return (s - last) * exp(-decay * t)
    }
  }

  // Broken electric-piano chords. Leave room for the selection, then build into online discovery.
  let harmony = [
    [38, 54, 57, 61, 64], [33, 52, 59, 61, 64], [35, 54, 57, 62, 66], [30, 52, 57, 61, 68],
    [31, 50, 57, 59, 66], [38, 52, 57, 61, 66], [35, 54, 57, 62, 64], [33, 52, 56, 59, 66],
  ]
  for bar in 0..<40 {
    let at = Double(bar * 2)
    let chord = harmony[(bar + (bar >= 23 ? 4 : 0)) % 8]
    let sparse = bar < 2 || (8...10).contains(bar) || (16...18).contains(bar) || bar >= 38
    let build = (23...35).contains(bar)
    for j in 1...4 {
      let pitch = tau * hz(chord[j])
      let pan = [-0.42, 0.36, -0.18, 0.55][j - 1]
      put(at + Double(j) * 0.014, 2.85, 0.042, pan) { t in
        let p = pitch * t
        let voice = sin(p + 0.63 * sin(2 * p) * exp(-5 * t)) + 0.45 * sin(p * 1.003)
        return voice * min(1, t * 12) * exp(-0.9 * t)
      }
    }
    let order = bar % 2 == 0 ? [4, 2, 1, 3, 2, 4] : [3, 1, 4, 2, 3, 1]
    for (j, off) in [0.0, 0.375, 0.75, 1.0, 1.5, 1.75].enumerated() {
      if sparse && j != 0 && j != 4 { continue }
      if !build && j == 5 { continue }
      glass(
        at + off, chord[order[j]] + (j == 0 || j == 3 ? 12 : 0), j == 0 ? 0.071 : 0.045,
        j % 2 == 0 ? -0.25 : 0.32)
    }
    if sparse { continue }
    bass(at, chord[0], 0.7)
    bass(at + 0.765, chord[0] + 12, 0.225)
    bass(at + 1.25, chord[0], 0.6)
    hit(at, 1)
    hit(at + 1, 0.78)
    if build {
      hit(at + 0.75, 0.54)
      hit(at + 1.75, 0.45)
    }
    for beat in [0.5, 1.5] {
      for d in [0.0, 0.011, 0.023] {
        var filtered = 0.0
        put(at + beat + d, 0.22, 0.09, d * 24 - 0.3) { t in
          filtered += (noise() - filtered) * 0.48
          return filtered * exp(-28 * t)
        }
      }
      put(at + beat, 0.12, 0.07) { t in sin(tau * 191 * t) * exp(-38 * t) }
    }
    for step in 0..<8 {
      if step % 2 == 1 || build {
        tick(
          at + Double(step) * 0.25 + 0.009, step % 2 == 1 ? 0.031 : 0.014,
          step % 3 == 0 ? 0.35 : -0.3, step == 7 ? 36 : 74)
      }
    }
  }
  for (i, key) in [38, 50, 54, 57, 61, 64, 69, 78].enumerated() {
    let p = tau * hz(key)
    put(80 + Double(i) * 0.047, 3.8, 0.075, Double(i - 4) * 0.12) { t in
      min(1, t * 60) * sin(p * t + 0.42 * exp(-5 * t) * sin(2 * p * t)) * exp(-0.85 * t)
    }
  }
  // Crossfeed delay on the musical bed, ahead of the dry UI transients.
  for i in 18000..<frames {
    for c in 0...1 {
      mix[2 * i + c] += mix[2 * (i - 18000) + 1 - c] * 0.18
    }
  }

  func glide(_ center: Double, _ span: Double, _ gain: Double, _ direction: Double) {
    for layer in [-1.0, 1.0] {
      var slow = 0.0
      var fast = 0.0
      put(center - span * 0.52 + direction * layer * 0.042, span, gain, layer * 0.74) { t in
        let u = t / span
        let weight = pow(sin(Double.pi * u), 4)
        let air = noise()
        fast += (air - fast) * (0.028 + 0.25 * weight)
        slow += (fast - slow) * 0.019
        return weight * (fast - slow + 0.7 * slow)
      }
    }
  }
  // The wide sweeps follow the camera. Smaller cuts retain a dry mechanical sound.
  for (i, time) in [
    1.20, 2.32, 4.05, 6.99, 9.32, 11.96, 15.45, 19.42, 21.72, 24.75,
    25.80, 29.14, 31.27, 33.03, 34.95, 36.84, 38.37, 39.85, 42.14,
    46.02, 48.76, 51.65, 54.42, 58.06, 60.81, 62.06, 64.91, 67.93,
    69.21, 70.85, 72.40, 74.90, 77.45, 79.64, 80.10,
  ].enumerated() {
    glide(time, 0.68, 0.117, i.isMultiple(of: 2) ? 1 : -1)
  }
  // Wheel pairs over the joints of the bridge. Reverse the pan as the train passes.
  for (start, interval) in [(0.025, 0.186), (70.38, 0.235)] {
    for j in 0..<7 {
      let pan = 0.64 - Double(j) * 0.208
      for offset in [0.0, 0.047] {
        let t0 = start + Double(j) * interval + offset
        put(t0, 0.14, (offset == 0 ? 0.094 : 0.054), pan) { t in
          exp(-38 * t) * (sin(tau * 119 * t) + 0.72 * sin(tau * 312 * t) + 0.42 * noise())
        }
      }
    }
  }
  for t in [1.52, 4.03, 13.50, 25.96, 31.85, 46.0, 68.08, 80.22] { hit(t, 0.68) }
  // Paper releases at the spine, then the free edge falls onto the left page.
  glide(12.98, 0.96, 0.195, -1)
  for i in 0..<8 {
    let pan = Double(i) * 0.18 - 0.63
    tick(4.36 + Double(i) * 0.065, 0.081, pan, 60)
    tick(19.96 + Double(i) * 0.1, 0.066, 0.37, 128)
    tick(79.36 + Double(i) * 0.079, 0.062, -pan, 60)
  }
  // The selection expands diagonally. Move a soft, rising friction sound across the page.
  for side in [-1.0, 1.0] {
    var smoothNoise = 0.0
    put(16.94, 2.07, 0.062, side * 0.62) { t in
      let u = t / 2.07
      smoothNoise += (noise() - smoothNoise) * (0.06 + 0.3 * u)
      let motion = sin(Double.pi * u) * (1 + side * (2 * u - 1))
      return motion * (smoothNoise + 0.15 * sin(tau * (288 * t + 62 * t * t)))
    }
  }
  // Mechanical down/up pairs and confirmation tones, panned toward the action.
  for time in [
    5.90, 7.98, 16.94, 19.05, 21.38, 27.2, 29.2, 30.35, 34.46, 43.01, 51.22, 53.0, 54.17, 54.9,
    55.45, 56.95,
    62.94, 64.45, 65.8, 67.50, 70.3, 74.36,
  ] {
    tick(time, 0.17, 0.24, 205)
    put(time, 0.10, 0.25, 0.26) { t in
      (sin(1900 * t) + 0.41 * sin(5480 * t)) * exp(-71 * t)
    }
    tick(time + 0.052, 0.08, 0.32, 190)
  }
  for time in [2.2, 21.45, 29.4, 34.6, 51.35, 57.05, 68.1, 74.7, 80.15] {
    glass(time, 81, 0.089, 0.21)
    glass(time + 0.11, 88, 0.057, 0.43)
  }
  for time in [0.51, 0.77, 10.24, 13.53, 22.39, 26.72, 38.48, 46.2, 52.25, 68.4, 78.5] {
    for i in 0..<4 { tick(time + Double(i) * 0.031, 0.043, Double(i) * 0.33 - 0.6, 45) }
  }
  for i in 0..<frames {
    let taper = min(1, Double(frames - i) / 42000, Double(i) / 720)
    for j in 0...1 { mix[2 * i + j] = taper * tanh(1.44 * mix[2 * i + j]) }
  }
  try mix.map { Float($0) }.withUnsafeBytes {
    try Data($0).write(to: URL(fileURLWithPath: "build/showcase/stereo.f32"))
  }
}
