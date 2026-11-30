// 產生 1024×1024 的 App 圖標：藍綠漸層底、白色虛線路線、紅色定位針
import AppKit

let size: CGFloat = 1024
let img = NSImage(size: NSSize(width: size, height: size))
img.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext

// macOS 圖標標準：內容 824×824，圓角約 185
let inset: CGFloat = 100
let body = CGRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
let shape = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.3).cgColor)
ctx.addPath(shape); ctx.setFillColor(NSColor.white.cgColor); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(shape); ctx.clip()
let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                      colors: [NSColor(red: 0.10, green: 0.45, blue: 0.95, alpha: 1).cgColor,
                               NSColor(red: 0.05, green: 0.78, blue: 0.70, alpha: 1).cgColor] as CFArray,
                      locations: [0, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: body.minX, y: body.maxY), end: CGPoint(x: body.maxX, y: body.minY), options: [])

// 淡淡的地圖格線
ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.10).cgColor)
ctx.setLineWidth(6)
for i in stride(from: body.minX, through: body.maxX, by: 103) {
    ctx.move(to: CGPoint(x: i, y: body.minY)); ctx.addLine(to: CGPoint(x: i, y: body.maxY))
    ctx.move(to: CGPoint(x: body.minX, y: i)); ctx.addLine(to: CGPoint(x: body.maxX, y: i))
}
ctx.strokePath()

// 白色虛線路線
let route = CGMutablePath()
route.move(to: CGPoint(x: 230, y: 250))
route.addCurve(to: CGPoint(x: 520, y: 430), control1: CGPoint(x: 360, y: 240), control2: CGPoint(x: 330, y: 470))
route.addCurve(to: CGPoint(x: 512, y: 600), control1: CGPoint(x: 700, y: 390), control2: CGPoint(x: 640, y: 560))
ctx.addPath(route)
ctx.setStrokeColor(NSColor.white.cgColor)
ctx.setLineWidth(34); ctx.setLineCap(.round)
ctx.setLineDash(phase: 0, lengths: [1, 62])
ctx.strokePath()
ctx.setLineDash(phase: 0, lengths: [])

// 起點
ctx.setFillColor(NSColor.white.cgColor)
ctx.fillEllipse(in: CGRect(x: 230 - 38, y: 250 - 38, width: 76, height: 76))
ctx.setFillColor(NSColor(red: 0.2, green: 0.8, blue: 0.4, alpha: 1).cgColor)
ctx.fillEllipse(in: CGRect(x: 230 - 22, y: 250 - 22, width: 44, height: 44))

// 紅色定位針（尖端在 512,560）
let tip = CGPoint(x: 512, y: 560)
let r: CGFloat = 125
let c = CGPoint(x: tip.x, y: tip.y + 230)
let pin = CGMutablePath()
pin.move(to: tip)
pin.addCurve(to: CGPoint(x: c.x - r, y: c.y), control1: CGPoint(x: tip.x - 40, y: tip.y + 80), control2: CGPoint(x: c.x - r, y: c.y - 90))
pin.addArc(center: c, radius: r, startAngle: .pi, endAngle: 0, clockwise: true)
pin.addCurve(to: tip, control1: CGPoint(x: c.x + r, y: c.y - 90), control2: CGPoint(x: tip.x + 40, y: tip.y + 80))
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 20, color: NSColor.black.withAlphaComponent(0.35).cgColor)
ctx.addPath(pin); ctx.setFillColor(NSColor(red: 0.96, green: 0.26, blue: 0.24, alpha: 1).cgColor); ctx.fillPath()
ctx.restoreGState()
ctx.setFillColor(NSColor.white.cgColor)
ctx.fillEllipse(in: CGRect(x: c.x - 50, y: c.y - 50, width: 100, height: 100))
ctx.restoreGState()

img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
