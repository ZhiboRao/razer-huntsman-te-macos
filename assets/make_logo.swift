//
//  make_logo.swift — 程序化生成 App 图标 / generate the app logo.
//
//  设计:深色 squircle 背景 + 4×3 彩虹键帽网格(每个键帽竖向渐变 + 发光),
//  直观表达"逐键 RGB 键盘"。运行后生成 .iconset 全尺寸 PNG + logo.png。
//  Design: dark squircle + a 4×3 grid of rainbow keycaps (per-key vertical
//  gradient + glow) → "per-key RGB keyboard". Emits a full .iconset + logo.png.
//
//  用法 / usage:  swift assets/make_logo.swift   (在仓库根目录运行 / run at repo root)
//

import AppKit
import CoreGraphics

let COLS = 4
let ROWS = 3

/// 由色相取 RGB / RGB from hue.
func rgb(hue: CGFloat) -> (CGFloat, CGFloat, CGFloat) {
    let c = NSColor(calibratedHue: hue, saturation: 0.85, brightness: 1.0, alpha: 1)
    return (c.redComponent, c.greenComponent, c.blueComponent)
}

/// 在给定像素尺寸下绘制一张图标 / draw one icon at the given pixel size.
func drawLogo(size: CGFloat) -> CGImage {
    let px = Int(size)
    let cs = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8,
                        bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))

    // 背景 squircle / dark rounded-rect background.
    let margin = size * 0.06
    let rect = CGRect(x: margin, y: margin,
                      width: size - 2 * margin, height: size - 2 * margin)
    let corner = rect.width * 0.2237
    let bg = CGPath(roundedRect: rect, cornerWidth: corner,
                    cornerHeight: corner, transform: nil)
    ctx.addPath(bg)
    ctx.setFillColor(CGColor(red: 0.09, green: 0.09, blue: 0.11, alpha: 1))
    ctx.fillPath()

    // 键帽网格 / keycap grid.
    let pad = size * 0.17
    let inner = rect.insetBy(dx: pad, dy: pad)
    let gap = size * 0.035
    let kw = (inner.width - gap * CGFloat(COLS - 1)) / CGFloat(COLS)
    let kh = (inner.height - gap * CGFloat(ROWS - 1)) / CGFloat(ROWS)
    let kr = kw * 0.22

    for r in 0..<ROWS {
        for c in 0..<COLS {
            let idx = r * COLS + c
            let hue = CGFloat(idx) / CGFloat(ROWS * COLS)
            let (rr, gg, bb) = rgb(hue: hue)
            // 行 0 在顶部 / row 0 at the top.
            let x = inner.minX + CGFloat(c) * (kw + gap)
            let y = inner.maxY - kh - CGFloat(r) * (kh + gap)
            let kp = CGPath(roundedRect: CGRect(x: x, y: y, width: kw, height: kh),
                            cornerWidth: kr, cornerHeight: kr, transform: nil)

            // 发光 / glow.
            ctx.saveGState()
            ctx.setShadow(offset: .zero, blur: size * 0.018,
                          color: CGColor(red: rr, green: gg, blue: bb, alpha: 0.95))
            ctx.addPath(kp)
            ctx.setFillColor(CGColor(red: rr, green: gg, blue: bb, alpha: 1))
            ctx.fillPath()
            ctx.restoreGState()

            // 键帽竖向渐变光泽(顶亮底深)/ keycap vertical sheen.
            ctx.saveGState()
            ctx.addPath(kp)
            ctx.clip()
            let top = CGColor(red: min(1, rr + 0.28), green: min(1, gg + 0.28),
                              blue: min(1, bb + 0.28), alpha: 1)
            let bot = CGColor(red: rr * 0.85, green: gg * 0.85,
                              blue: bb * 0.85, alpha: 1)
            let grad = CGGradient(colorsSpace: cs,
                                  colors: [top, bot] as CFArray,
                                  locations: [0, 1])!
            ctx.drawLinearGradient(grad,
                                   start: CGPoint(x: x, y: y + kh),
                                   end: CGPoint(x: x, y: y),
                                   options: [])
            ctx.restoreGState()
        }
    }
    return ctx.makeImage()!
}

func writePNG(_ img: CGImage, to path: String) {
    let rep = NSBitmapImageRep(cgImage: img)
    let data = rep.representation(using: .png, properties: [:])!
    try! data.write(to: URL(fileURLWithPath: path))
}

let fm = FileManager.default
let iconset = "assets/RazerMenuBar.iconset"
try? fm.createDirectory(atPath: iconset, withIntermediateDirectories: true)

// Apple iconset 所需尺寸 / required iconset entries.
let entries: [(String, CGFloat)] = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
]
for (name, sz) in entries {
    writePNG(drawLogo(size: sz), to: "\(iconset)/\(name)")
}
// README 用的大图 / banner image for the README.
writePNG(drawLogo(size: 512), to: "assets/logo.png")
print("logo generated: \(iconset) + assets/logo.png")
