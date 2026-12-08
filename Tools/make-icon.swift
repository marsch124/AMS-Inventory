import AppKit
import CoreGraphics

// App icon: a flat calm indigo #3C3489 and ONE white hand-drawn symbol — a house with a price tag inside it
// (everything you own, where it lives, what it is worth). 24-point grid, stroke 1.9, round ends, no fill, opaque
// (TestFlight refuses transparency). Hand-drawn, because Apple's licence does not allow SF Symbols in app icons.
// Run from the repo:  swift Tools/make-icon.swift
let violet = CGColor(red: 0x3C / 255.0, green: 0x34 / 255.0, blue: 0x89 / 255.0, alpha: 1)
func symbol(_ ctx: CGContext) {
    // The house: a roof drawn a little freehand, and the walls.
    let house = CGMutablePath()
    house.move(to: CGPoint(x: 2.6, y: 11.4))
    house.addCurve(to: CGPoint(x: 12.0, y: 3.6), control1: CGPoint(x: 5.6, y: 8.8), control2: CGPoint(x: 9.0, y: 5.9))
    house.addCurve(to: CGPoint(x: 21.4, y: 11.3), control1: CGPoint(x: 15.1, y: 6.0), control2: CGPoint(x: 18.4, y: 8.7))
    house.move(to: CGPoint(x: 5.0, y: 9.6)); house.addLine(to: CGPoint(x: 5.1, y: 20.3)); house.addLine(to: CGPoint(x: 18.9, y: 20.2))
    house.addLine(to: CGPoint(x: 19.0, y: 9.5))
    ctx.addPath(house); ctx.setLineWidth(1.9); ctx.strokePath()
    // The tag, lying a little tilted, with its hole and a short string.
    let tag = CGMutablePath()
    tag.move(to: CGPoint(x: 7.4, y: 12.4)); tag.addLine(to: CGPoint(x: 13.6, y: 11.9)); tag.addLine(to: CGPoint(x: 16.9, y: 15.0))
    tag.addLine(to: CGPoint(x: 13.9, y: 18.1)); tag.addLine(to: CGPoint(x: 7.7, y: 18.5)); tag.closeSubpath()
    ctx.addPath(tag); ctx.setLineWidth(1.9); ctx.strokePath()
    ctx.addEllipse(in: CGRect(x: 13.0, y: 14.3, width: 1.5, height: 1.5)); ctx.setLineWidth(1.0); ctx.strokePath()
}
func draw(size: Int) -> CGImage {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.setFillColor(violet); ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
    let s = CGFloat(size) * 0.76 / 24, off = (CGFloat(size) - 24 * s) / 2
    ctx.translateBy(x: off, y: CGFloat(size) - off); ctx.scaleBy(x: s, y: -s)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    ctx.setLineCap(.round); ctx.setLineJoin(.round)
    symbol(ctx)
    return ctx.makeImage()!
}
let dir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("App/Resources/Assets.xcassets/AppIcon.appiconset")
try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
try! NSBitmapImageRep(cgImage: draw(size: 1024)).representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent("icon-1024.png"))
print("wrote icon to", dir.path)
