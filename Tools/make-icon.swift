// Иконка приложения в стиле ImageKit. Перегенерировать (из корня репо):
//   cd "$(mktemp -d)" && swift ~-/Tools/make-icon.swift && iconutil -c icns AppIcon.iconset -o ~-/Resources/AppIcon.icns
import AppKit
// Иконка TextKit в стиле ImageKit: светлая плашка, чёрный круг, белый символ.
func render(_ px: Int) -> Data {
    let s = CGFloat(px) / 1024
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: s, y: s)
    // Плашка по сетке macOS: 824×824, отступ 100, радиус ~185, мягкая тень.
    let plate = NSRect(x: 100, y: 100, width: 824, height: 824)
    let path = NSBezierPath(roundedRect: plate, xRadius: 185, yRadius: 185)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: NSColor.black.withAlphaComponent(0.28).cgColor)
    NSColor.white.setFill(); path.fill()
    ctx.restoreGState()
    NSGradient(starting: NSColor(white: 0.985, alpha: 1), ending: NSColor(white: 0.90, alpha: 1))!.draw(in: path, angle: -90)
    // Чёрный круг с едва заметным объёмом.
    let d: CGFloat = 640
    let circle = NSBezierPath(ovalIn: NSRect(x: 512 - d/2, y: 512 - d/2, width: d, height: d))
    NSGradient(starting: NSColor(white: 0.17, alpha: 1), ending: NSColor(white: 0.07, alpha: 1))!.draw(in: circle, angle: -90)
    // Белый символ с лёгкой тенью.
    let cfg = NSImage.SymbolConfiguration(pointSize: 300, weight: .medium)
        .applying(.init(paletteColors: [.white]))
    let sym = NSImage(systemSymbolName: "waveform.path.ecg.text", accessibilityDescription: nil)!.withSymbolConfiguration(cfg)!
    let sz = sym.size, k = 400 / max(sz.width, sz.height)
    let r = NSRect(x: 512 - sz.width*k/2, y: 512 - sz.height*k/2, width: sz.width*k, height: sz.height*k)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 14, color: NSColor.black.withAlphaComponent(0.45).cgColor)
    sym.draw(in: r)
    ctx.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
let dir = "AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
for (n, px) in [(16,16),(16,32),(32,32),(32,64),(128,128),(128,256),(256,256),(256,512),(512,512),(512,1024)] {
    let name = px == n ? "icon_\(n)x\(n).png" : "icon_\(n)x\(n)@2x.png"
    try! render(px).write(to: URL(fileURLWithPath: "\(dir)/\(name)"))
}
