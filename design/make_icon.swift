// Makes packaging/AppIcon.icns and Sources/HerculesResolve/Resources/icon.png from design/icon.svg:  swift design/make_icon.swift   (in the project folder)
import Cocoa
let svg = NSImage(contentsOfFile: "design/icon.svg")!, set = NSTemporaryDirectory() + "HerculesResolve.iconset"
try? FileManager.default.removeItem(atPath: set); try! FileManager.default.createDirectory(atPath: set, withIntermediateDirectories: true)
try! FileManager.default.createDirectory(atPath: "packaging", withIntermediateDirectories: true)
func png(_ px: Int, _ path: String) {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r); NSGraphicsContext.current!.imageInterpolation = .high
    svg.draw(in: NSRect(x: 0, y: 0, width: px, height: px)); NSGraphicsContext.restoreGraphicsState()
    try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
for s in [16, 32, 128, 256, 512] { png(s, "\(set)/icon_\(s)x\(s).png"); png(s * 2, "\(set)/icon_\(s)x\(s)@2x.png") }
png(512, "Sources/HerculesResolve/Resources/icon.png")
let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil"); p.arguments = ["-c", "icns", set, "-o", "packaging/AppIcon.icns"]; try! p.run(); p.waitUntilExit(); exit(p.terminationStatus)
