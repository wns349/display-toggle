// Renders the app icon to Resources/AppIcon-1024.png: a white tile with a black
// monitor showing an on/off switch. Black, white and greys only.
// Run: swift scripts/make-icon.swift   (from the repository root)
import AppKit

let size = 1024
let ink = NSColor(srgbRed: 0x16 / 255, green: 0x16 / 255, blue: 0x18 / 255, alpha: 1)

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
let gc = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = gc
let ctx = gc.cgContext
// Use top-left origin so the coordinates below read like a design spec.
ctx.translateBy(x: 0, y: CGFloat(size))
ctx.scaleBy(x: 1, y: -1)

func rect(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) -> CGRect {
    CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
}

// Tile: 824px rounded square, soft shadow, faint hairline edge.
let tile = NSBezierPath(roundedRect: rect(100, 100, 924, 924), xRadius: 185, yRadius: 185)
ctx.saveGState()
// Shadow offsets are in device space, so negative y points down.
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 20, color: NSColor.black.withAlphaComponent(0.25).cgColor)
NSColor.white.setFill()
tile.fill()
ctx.restoreGState()
// Top #FFFFFF to bottom #ECECEE (gradient angles ignore the flip).
NSGradient(colors: [.white, NSColor(srgbRed: 0xEC / 255, green: 0xEC / 255, blue: 0xEE / 255, alpha: 1)])!
    .draw(in: tile, angle: 90)
NSColor.black.withAlphaComponent(0.10).setStroke()
tile.lineWidth = 2
tile.stroke()

// Monitor: 560x380 centered at (512, 450), stroke 40.
ink.setStroke()
ink.setFill()
let screen = NSBezierPath(roundedRect: rect(232, 260, 792, 640), xRadius: 34, yRadius: 34)
screen.lineWidth = 40
screen.stroke()
// Stand: neck 36x70, base 220x40.
NSBezierPath(rect: rect(494, 660, 530, 730)).fill()
NSBezierPath(roundedRect: rect(402, 730, 622, 770), xRadius: 20, yRadius: 20).fill()

// Switch, in the "on" position: ink pill, white knob on the right.
NSBezierPath(roundedRect: rect(402, 395, 622, 505), xRadius: 55, yRadius: 55).fill()
NSColor.white.setFill()
NSBezierPath(ovalIn: rect(518, 405, 612, 495)).fill()

NSGraphicsContext.restoreGraphicsState()
let out = URL(fileURLWithPath: "Resources/AppIcon-1024.png")
try! rep.representation(using: .png, properties: [:])!.write(to: out)
print("wrote \(out.path)")
