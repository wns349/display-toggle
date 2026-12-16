// Renders the app icon to Resources/AppIcon-1024.png.
// Run: swift scripts/make-icon.swift
import AppKit

let size: CGFloat = 1024
let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext

// macOS icon grid: 824pt rounded square centered in 1024.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)

// Soft drop shadow.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.28).cgColor)
NSColor(srgbRed: 0.12, green: 0.31, blue: 0.76, alpha: 1).setFill()
tilePath.fill()
ctx.restoreGState()

// Deep blue -> slightly lighter blue gradient (top lighter).
NSGradient(colors: [
    NSColor(srgbRed: 0x1A / 255, green: 0x46 / 255, blue: 0xB8 / 255, alpha: 1),
    NSColor(srgbRed: 0x2F / 255, green: 0x6F / 255, blue: 0xEB / 255, alpha: 1),
])!.draw(in: tilePath, angle: 90)

let white = NSColor.white
white.setStroke()
white.setFill()

// Monitor body (outline).
let screen = CGRect(x: 262, y: 390, width: 500, height: 330)
let body = NSBezierPath(roundedRect: screen, xRadius: 36, yRadius: 36)
body.lineWidth = 40
body.stroke()

// Stand.
let neck = NSBezierPath()
neck.move(to: CGPoint(x: 512, y: 370))
neck.line(to: CGPoint(x: 512, y: 300))
neck.lineWidth = 40
neck.stroke()
let foot = NSBezierPath()
foot.move(to: CGPoint(x: 412, y: 290))
foot.line(to: CGPoint(x: 612, y: 290))
foot.lineWidth = 40
foot.lineCapStyle = .round
foot.stroke()

// Power glyph in the screen.
let center = CGPoint(x: screen.midX, y: screen.midY - 6)
let arc = NSBezierPath()
arc.appendArc(withCenter: center, radius: 82, startAngle: 120, endAngle: 60, clockwise: false)
arc.lineWidth = 30
arc.lineCapStyle = .round
arc.stroke()
let bar = NSBezierPath()
bar.move(to: CGPoint(x: center.x, y: center.y + 18))
bar.line(to: CGPoint(x: center.x, y: center.y + 108))
bar.lineWidth = 30
bar.lineCapStyle = .round
bar.stroke()

image.unlockFocus()

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = image.size
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
image.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
NSGraphicsContext.restoreGraphicsState()
let out = URL(fileURLWithPath: "Resources/AppIcon-1024.png")
try! rep.representation(using: .png, properties: [:])!.write(to: out)
print("wrote \(out.path)")
