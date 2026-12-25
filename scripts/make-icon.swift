// Draws SpeedX's 1024×1024 app icon. Usage: swift scripts/make-icon.swift Resources/AppIcon.png
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png"
let size: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
let space = CGColorSpaceCreateDeviceRGB()
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(red: r, green: g, blue: b, alpha: a) }
func rad(_ deg: CGFloat) -> CGFloat { deg * .pi / 180 }

let mint = rgb(0.20, 0.90, 0.66)
let cyan = rgb(0.22, 0.78, 1.00)
let peri = rgb(0.48, 0.56, 1.00)

// macOS icon grid: 824×824 tile, corner radius ≈ 185.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)

// Drop shadow under the tile.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0, 0, 0, 0.4))
ctx.addPath(tilePath); ctx.setFillColor(rgb(0, 0, 0)); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(tilePath); ctx.clip()

// Background: deep navy, a little lighter at the top.
let bg = CGGradient(colorsSpace: space, colors: [rgb(0.11, 0.14, 0.32), rgb(0.05, 0.06, 0.15)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

// Soft cyan glow behind the gauge.
let glow = CGGradient(colorsSpace: space, colors: [rgb(0.22, 0.78, 1.0, 0.28), rgb(0.22, 0.78, 1.0, 0)] as CFArray, locations: [0, 1])!
let center = CGPoint(x: 512, y: 470)
ctx.drawRadialGradient(glow, startCenter: center, startRadius: 0, endCenter: center, endRadius: 400, options: [])

// Gauge track (full sweep, faint).
let radius: CGFloat = 270
let width: CGFloat = 66
ctx.setLineCap(.round)
ctx.setLineWidth(width)
ctx.addArc(center: center, radius: radius, startAngle: rad(210), endAngle: rad(-30), clockwise: true)
ctx.setStrokeColor(rgb(1, 1, 1, 0.10)); ctx.strokePath()

// Active arc with a mint → cyan → periwinkle gradient and a glow.
let needleAngle: CGFloat = 28
func activeArc() {
    ctx.addArc(center: center, radius: radius, startAngle: rad(210), endAngle: rad(needleAngle), clockwise: true)
}
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 40, color: rgb(0.22, 0.78, 1.0, 0.75))
ctx.setLineWidth(width); activeArc(); ctx.setStrokeColor(cyan); ctx.strokePath()
ctx.restoreGState()
ctx.saveGState()
ctx.setLineWidth(width); activeArc(); ctx.replacePathWithStrokedPath(); ctx.clip()
let arcGrad = CGGradient(colorsSpace: space, colors: [mint, cyan, peri] as CFArray, locations: [0, 0.5, 1])!
ctx.drawLinearGradient(arcGrad, start: CGPoint(x: 200, y: 300), end: CGPoint(x: 820, y: 640), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
ctx.restoreGState()

// Tick marks inside the arc.
ctx.setLineCap(.round)
for i in 0...8 {
    let a = rad(210 - CGFloat(i) * 30)
    let major = i % 2 == 0
    let r1 = radius - width / 2 - 30
    let r2 = r1 - (major ? 42 : 24)
    ctx.move(to: CGPoint(x: center.x + r1 * cos(a), y: center.y + r1 * sin(a)))
    ctx.addLine(to: CGPoint(x: center.x + r2 * cos(a), y: center.y + r2 * sin(a)))
    ctx.setLineWidth(major ? 14 : 9)
    ctx.setStrokeColor(rgb(1, 1, 1, major ? 0.55 : 0.30))
    ctx.strokePath()
}

// Needle.
let na = rad(needleAngle)
let tip = CGPoint(x: center.x + (radius - 46) * cos(na), y: center.y + (radius - 46) * sin(na))
let perp = na + .pi / 2
let baseHalf: CGFloat = 26
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 18, color: rgb(0, 0, 0, 0.45))
ctx.move(to: tip)
ctx.addLine(to: CGPoint(x: center.x + baseHalf * cos(perp), y: center.y + baseHalf * sin(perp)))
ctx.addLine(to: CGPoint(x: center.x - 40 * cos(na), y: center.y - 40 * sin(na)))
ctx.addLine(to: CGPoint(x: center.x - baseHalf * cos(perp), y: center.y - baseHalf * sin(perp)))
ctx.closePath()
ctx.setFillColor(rgb(1, 1, 1)); ctx.fillPath()
ctx.restoreGState()

// Hub.
ctx.setFillColor(rgb(1, 1, 1)); ctx.fillEllipse(in: CGRect(x: center.x - 50, y: center.y - 50, width: 100, height: 100))
ctx.setFillColor(rgb(0.08, 0.10, 0.24)); ctx.fillEllipse(in: CGRect(x: center.x - 22, y: center.y - 22, width: 44, height: 44))

// Glassy highlight across the top half of the tile.
let shine = CGGradient(colorsSpace: space, colors: [rgb(1, 1, 1, 0.16), rgb(1, 1, 1, 0)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(shine, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 560), options: [])
ctx.restoreGState()

// Thin inner rim.
ctx.addPath(CGPath(roundedRect: tile.insetBy(dx: 2, dy: 2), cornerWidth: 183, cornerHeight: 183, transform: nil))
ctx.setLineWidth(4); ctx.setStrokeColor(rgb(1, 1, 1, 0.14)); ctx.strokePath()

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
