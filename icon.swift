// Draws AppIcon.icns: a calendar page with a camera on it.
import AppKit
func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current!.cgContext.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
    }
    let blue = NSColor(srgbRed: 0.05, green: 0.42, blue: 0.98, alpha: 1)
    NSGradient(starting: NSColor(srgbRed: 0.30, green: 0.66, blue: 1, alpha: 1), ending: blue)!.draw(in: box(100, 100, 824, 824, 186), angle: -90)
    let page = box(252, 252, 520, 500, 92)
    NSColor.white.setFill(); page.fill()
    for x in [372, 612] as [CGFloat] { box(x, 700, 40, 112, 20).fill() }
    blue.setFill(); blue.setStroke()
    box(334, 368, 224, 190, 46).fill()
    let lens = NSBezierPath()
    lens.move(to: NSPoint(x: 598, y: 478)); lens.line(to: NSPoint(x: 676, y: 528))
    lens.line(to: NSPoint(x: 676, y: 398)); lens.line(to: NSPoint(x: 598, y: 448)); lens.close()
    lens.lineJoinStyle = .round; lens.lineWidth = 26; lens.stroke(); lens.fill()
    NSColor(srgbRed: 0.05, green: 0.42, blue: 0.98, alpha: 0.28).setFill()
    box(334, 622, 356, 32, 16).fill()
    return rep.representation(using: .png, properties: [:])!
}
let set = URL(fileURLWithPath: CommandLine.arguments[1])
try! FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try! draw(size).write(to: set.appending(path: "icon_\(size)x\(size).png"))
    try! draw(size * 2).write(to: set.appending(path: "icon_\(size)x\(size)@2x.png"))
}
