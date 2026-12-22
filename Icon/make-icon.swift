// Renders the Model Inbox app icon: a white tray on dark, with a four-colour spark landing in it.
// Usage: swift Icon/make-icon.swift Icon/icon-1024.png [--no-rim]
import AppKit

let size = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon-1024.png"
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
let rgb = CGColorSpaceCreateDeviceRGB()
func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(colorSpace: rgb, components: [r, g, b, a])! }

// Dark body on the macOS icon grid (824 pt, inset 100 pt).
let body = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil)
ctx.saveGState()
ctx.addPath(body); ctx.clip()
ctx.drawLinearGradient(CGGradient(colorsSpace: rgb, colors: [color(0.19, 0.19, 0.22), color(0.075, 0.075, 0.09)] as CFArray, locations: [0, 1])!,
                       start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
let rim = !CommandLine.arguments.contains("--no-rim") // the website draws its own hairline
if rim { ctx.addPath(body); ctx.setStrokeColor(color(1, 1, 1, 0.13)); ctx.setLineWidth(6); ctx.strokePath() }
ctx.restoreGState()

/// Polygon with a corner radius per point: (x, y, radius).
func rounded(_ pts: [(CGFloat, CGFloat, CGFloat)], closed: Bool) -> CGMutablePath {
    let p = CGMutablePath(), n = pts.count
    func pt(_ i: Int) -> CGPoint { CGPoint(x: pts[i % n].0, y: pts[i % n].1) }
    if closed {
        p.move(to: CGPoint(x: (pt(0).x + pt(n - 1).x) / 2, y: (pt(0).y + pt(n - 1).y) / 2))
        for i in 0..<n { p.addArc(tangent1End: pt(i), tangent2End: pt(i + 1), radius: pts[i].2) }
        p.closeSubpath()
    } else {
        p.move(to: pt(0))
        for i in 1..<(n - 1) { p.addArc(tangent1End: pt(i), tangent2End: pt(i + 1), radius: pts[i].2) }
        p.addLine(to: pt(n - 1))
    }
    return p
}

/// Four-point spark with softly rounded tips.
func sparkCore(_ c: CGPoint, _ r: CGFloat, _ k: CGFloat) -> CGPath {
    let p = CGMutablePath()
    let tips = [CGPoint(x: c.x, y: c.y + r), CGPoint(x: c.x + r, y: c.y), CGPoint(x: c.x, y: c.y - r), CGPoint(x: c.x - r, y: c.y)]
    p.move(to: tips[0])
    for i in 0..<4 {
        let a = tips[i], b = tips[(i + 1) % 4]
        p.addCurve(to: b, control1: CGPoint(x: c.x + (a.x - c.x) * k, y: c.y + (a.y - c.y) * k),
                   control2: CGPoint(x: c.x + (b.x - c.x) * k, y: c.y + (b.y - c.y) * k))
    }
    p.closeSubpath()
    return p
}
let tip: CGFloat = 22

let center = CGPoint(x: 512, y: 622), radius: CGFloat = 178
let k: CGFloat = 0.3
var tray: [CGPath] = [] // filled one by one, so overlaps always merge
/// Open tray: front panel with a round scoop, plus two slanted walls that stop short of the spark's arms.
func openTray(panelTop: CGFloat, scoop: CGFloat, wallTop: CGPoint, wall: CGFloat) {
    let l: CGFloat = 222, r: CGFloat = 802, b: CGFloat = 220
    let p = CGMutablePath()
    p.move(to: CGPoint(x: l, y: panelTop))
    p.addLine(to: CGPoint(x: 512 - scoop - 40, y: panelTop))
    p.addCurve(to: CGPoint(x: 512, y: panelTop - 92), control1: CGPoint(x: 512 - scoop + 34, y: panelTop), control2: CGPoint(x: 512 - scoop + 30, y: panelTop - 92))
    p.addCurve(to: CGPoint(x: 512 + scoop + 40, y: panelTop), control1: CGPoint(x: 512 + scoop - 30, y: panelTop - 92), control2: CGPoint(x: 512 + scoop - 34, y: panelTop))
    p.addLine(to: CGPoint(x: r, y: panelTop))
    p.addArc(tangent1End: CGPoint(x: r, y: b), tangent2End: CGPoint(x: 512, y: b), radius: 104)
    p.addArc(tangent1End: CGPoint(x: l, y: b), tangent2End: CGPoint(x: l, y: panelTop), radius: 104)
    p.closeSubpath()
    tray.append(p)
    for m in [CGFloat(1), -1] {
        // Wall: outer edge continues the panel's side, rounded at the shoulder and at the top.
        let w = rounded([(512 - m * (512 - l), panelTop - 60, 0), (512 - m * (512 - l), panelTop + 14, 50),
                         (512 - m * (512 - wallTop.x), wallTop.y, wall / 2.05), (512 - m * (512 - wallTop.x - wall * 1.12), wallTop.y, wall / 2.05),
                         (512 - m * (512 - l - wall), panelTop + 6, 24), (512 - m * (512 - l - wall), panelTop - 60, 0)], closed: false)
        w.closeSubpath()
        tray.append(w)
    }
}
openTray(panelTop: 428, scoop: 130, wallTop: CGPoint(x: 296, y: 588), wall: 54)
let core = sparkCore(center, radius, k)

ctx.setFillColor(color(0.97, 0.97, 0.98))
for part in tray { ctx.addPath(part); ctx.fillPath() }

// Rainbow spark: orange, blue, green and purple, one per tip.
let spark = CGMutablePath()
spark.addPath(core)
spark.addPath(core.copy(strokingWithWidth: tip, lineCap: .round, lineJoin: .round, miterLimit: 10))
let orange = color(1.0, 0.68, 0.33), blue = color(0.38, 0.72, 1.0), green = color(0.36, 0.90, 0.58), purple = color(0.82, 0.48, 1.0)
ctx.saveGState()
ctx.addPath(spark); ctx.clip()
// Conic blend, drawn as fine wedges: blue at 0°, then orange, purple, green.
let stops = [blue, orange, purple, green, blue].map { $0.components! }
for i in 0..<1440 {
    let t = CGFloat(i) / 360, j = Int(t), f = t - CGFloat(j)
    let e = f * f * (3 - 2 * f), c = (0..<3).map { stops[j][$0] + (stops[j + 1][$0] - stops[j][$0]) * e }
    let a0 = t * .pi / 2, a1 = a0 + 0.008, far = radius * 1.6
    ctx.setFillColor(color(c[0], c[1], c[2]))
    ctx.move(to: center)
    ctx.addLine(to: CGPoint(x: center.x + cos(a0) * far, y: center.y + sin(a0) * far))
    ctx.addLine(to: CGPoint(x: center.x + cos(a1) * far, y: center.y + sin(a1) * far))
    ctx.fillPath()
}
ctx.drawRadialGradient(CGGradient(colorsSpace: rgb, colors: [color(1, 1, 1, 0.95), color(1, 1, 1, 0)] as CFArray, locations: [0, 1])!,
                       startCenter: center, startRadius: 0, endCenter: center, endRadius: radius * 0.55, options: [])
ctx.restoreGState()

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
