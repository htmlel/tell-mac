// Draws Tell's icon (the blue tile Sift and Sill use, white speech bubble, three dots) to the PNG path given as the first argument. Run by build.sh.
import AppKit
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
func rgb(_ h: Int) -> NSColor { NSColor(red: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1) }

// Apple's icon grid: 824pt tile centred in 1024
let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
NSGradient(starting: rgb(0x56B9FF), ending: rgb(0x1560DC))!.draw(in: tile, angle: -90)

rgb(0xFAFCFF).set()
NSBezierPath(roundedRect: NSRect(x: 252, y: 400, width: 520, height: 340), xRadius: 150, yRadius: 150).fill()
let tail = NSBezierPath()
tail.move(to: NSPoint(x: 330, y: 440)); tail.line(to: NSPoint(x: 300, y: 290)); tail.line(to: NSPoint(x: 470, y: 410)); tail.close()
tail.lineJoinStyle = .round; tail.lineWidth = 36
tail.fill(); tail.stroke()

rgb(0x1F7AEC).set()
for x in [402.0, 512.0, 622.0] { NSBezierPath(ovalIn: NSRect(x: x - 34, y: 536, width: 68, height: 68)).fill() }

try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
