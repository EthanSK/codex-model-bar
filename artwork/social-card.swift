// From the repository root on macOS, run: swift artwork/social-card.swift
// Keep the actual wide screenshot in the README and on the site. The link preview
// illustrates one model switch at a readable size instead. — GPT-6.3 Astra
import AppKit
import CryptoKit

struct Project: Decodable { let app: String }
let app = try JSONDecoder().decode(Project.self, from: Data(contentsOf: URL(fileURLWithPath: "release-config.json"))).app
let models = ["GPT-6.3 Astra", "Opus 5.6", "Gemini 4 Neon"]
let tagline = "Switch models in one click."

let canvas = NSRect(x: 0, y: 0, width: 1200, height: 630)
let pixels = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(canvas.width), pixelsHigh: Int(canvas.height),
                              bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                              colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: pixels)!
let graphics = NSGraphicsContext.current!.cgContext
graphics.translateBy(x: 0, y: canvas.height)
graphics.scaleBy(x: 1, y: -1)
NSGraphicsContext.current = NSGraphicsContext(cgContext: graphics, flipped: true)

func ink(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}

func type(_ value: String, at x: CGFloat, _ y: CGFloat, size: CGFloat, weight: NSFont.Weight,
          tracking: CGFloat, color: Int) {
    let text = NSAttributedString(string: value, attributes: [
        .font: NSFont.systemFont(ofSize: size, weight: weight), .kern: tracking, .foregroundColor: ink(color)
    ])
    text.draw(at: NSPoint(x: x - text.size().width / 2, y: y - text.size().height / 2))
}

// A light desktop backdrop that stays clear behind the title. — GPT-6.3 Astra
func ribbon(_ start: CGFloat, _ c1: NSPoint, _ c2: NSPoint, _ end: CGFloat, _ colors: [Int]) {
    let path = NSBezierPath()
    path.move(to: .init(x: 0, y: start))
    path.curve(to: .init(x: 1200, y: end), controlPoint1: c1, controlPoint2: c2)
    path.line(to: .init(x: 1200, y: 630))
    path.line(to: .init(x: 0, y: 630))
    path.close()
    NSGradient(colors: colors.map(ink))!.draw(in: path, angle: 24)
}

NSGradient(colors: [ink(0xeff6ff), ink(0xd5eaff), ink(0x86bcff)])!.draw(in: canvas, angle: 84)
ribbon(205, .init(x: 326, y: 606), .init(x: 859, y: 611), 115, [0xb4d9ff, 0x8cbbff, 0x459af9])
ribbon(320, .init(x: 366, y: 660), .init(x: 853, y: 514), 253, [0x68b8ff, 0x126aed, 0x6b9eff])
ribbon(520, .init(x: 283, y: 324), .init(x: 718, y: 690), 449, [0x176eef, 0x163ebe, 0x234ee5])
ribbon(462, .init(x: 281, y: 477), .init(x: 584, y: 684), 551, [0x1b54db, 0x548eff, 0x84cfff])

let icon = NSImage(contentsOfFile: "docs/assets/app-icon.png")!
icon.draw(in: NSRect(x: 123, y: 79, width: 150, height: 150), from: .zero,
          operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
type(app, at: 680, 152, size: 99, weight: .bold, tracking: -0.7, color: 0x101b2d)
type(tagline, at: 600, 263, size: 50, weight: .medium, tracking: 0, color: 0x243b60)

// Enlarge the model row so the active choice and pointer survive a phone-size crop. — GPT-6.3 Astra
let toolbar = NSBezierPath(roundedRect: .init(x: 77, y: 351, width: 1046, height: 127), xRadius: 32, yRadius: 32)
graphics.saveGState()
graphics.setShadow(offset: CGSize(width: 0, height: -16), blur: 32, color: ink(0x06163e).withAlphaComponent(0.39).cgColor)
ink(0x131722).setFill()
toolbar.fill()
graphics.restoreGState()
NSGradient(starting: ink(0x333845), ending: ink(0x181d29))!.draw(in: toolbar, angle: 90)
toolbar.lineWidth = 2
ink(0x545b6b).setStroke()
toolbar.stroke()
let choice = NSBezierPath(roundedRect: .init(x: 458, y: 367, width: 279, height: 95), xRadius: 20, yRadius: 20)
NSGradient(starting: ink(0x2684ff), ending: ink(0x0664da))!.draw(in: choice, angle: 90)
type(models[0], at: 272, 413, size: 43, weight: .medium, tracking: 0, color: 0xf0f4ff)
type(models[1], at: 598, 413, size: 43, weight: .semibold, tracking: 0, color: 0xffffff)
type(models[2], at: 926, 413, size: 43, weight: .medium, tracking: 0, color: 0xf0f4ff)

let pointer = NSBezierPath()
pointer.move(to: .init(x: 690, y: 438))
for (x, y) in [(699, 529), (721, 505), (745, 547), (763, 537), (739, 495), (772, 490)] {
    pointer.line(to: NSPoint(x: x, y: y))
}
pointer.close()
pointer.lineJoinStyle = .round
pointer.lineWidth = 11
graphics.setShadow(offset: CGSize(width: 0, height: -4), blur: 8, color: ink(0x071327).withAlphaComponent(0.45).cgColor)
NSColor.white.setStroke()
pointer.stroke()
graphics.setShadow(offset: .zero, blur: 0, color: nil)
ink(0x0c1321).setFill()
pointer.fill()

// Pages serves static HTML. Publish the same title, copy and versioned image URL
// for both crawlers without relying on JavaScript or a custom Pages build. — GPT-6.3 Astra
let png = pixels.representation(using: .png, properties: [:])!
let revision = SHA256.hash(data: png).prefix(6).map { String(format: "%02x", $0) }.joined()
let page = URL(fileURLWithPath: "docs/index.html")
var html = try String(contentsOf: page, encoding: .utf8)
guard let canonical = html.firstMatch(of: #/<link rel="canonical" href="(https://[^"]+/)">/#),
      let start = html.range(of: "<!-- Generated by artwork/social-card.swift -->")?.upperBound,
      let end = html.range(of: "  <!-- End link preview -->")?.lowerBound, start < end else {
    fatalError("Expected the canonical Pages link and preview markers in docs/index.html")
}
let url = String(canonical.1)
let asset = "assets/social-card.png"
let image = "\(url)\(asset)?v=\(revision)"
let title = "\(app) for macOS"
let description = "Switch between GPT, Claude and Gemini in one click. Adjust reasoning and response speed right below your Codex chat."
let alt = "\(app). \(tagline) A pointer selects \(models[1]) between \(models[0]) and \(models[2])."
html.replaceSubrange(start..<end, with: """

  <title>\(title)</title>
  <meta name="description" content="\(description)">
  <meta property="og:type" content="website">
  <meta property="og:site_name" content="\(app)">
  <meta property="og:url" content="\(url)">
  <meta property="og:title" content="\(title)">
  <meta property="og:description" content="\(description)">
  <meta property="og:image" content="\(image)">
  <meta property="og:image:type" content="image/png">
  <meta property="og:image:width" content="\(pixels.pixelsWide)">
  <meta property="og:image:height" content="\(pixels.pixelsHigh)">
  <meta property="og:image:alt" content="\(alt)">
  <meta name="twitter:card" content="summary_large_image">
  <meta name="twitter:title" content="\(title)">
  <meta name="twitter:description" content="\(description)">
  <meta name="twitter:image" content="\(image)">
  <meta name="twitter:image:alt" content="\(alt)">

""")
try png.write(to: page.deletingLastPathComponent().appendingPathComponent(asset), options: .atomic)
try html.write(to: page, atomically: true, encoding: .utf8)
