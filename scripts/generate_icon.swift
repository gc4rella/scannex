#!/usr/bin/env swift
import AppKit
import CoreGraphics

// MARK: - Config
let outputDir = "Assets/AppIcon.iconset"
let sizes = [16, 32, 64, 128, 256, 512, 1024]

// MARK: - Colors
let bgColor = NSColor(red: 0.110, green: 0.110, blue: 0.118, alpha: 1)   // #1C1C1E
let docColor = NSColor(red: 0.961, green: 0.961, blue: 0.969, alpha: 1)  // #F5F5F7
let lineColor = NSColor(red: 0.482, green: 0.380, blue: 1.000, alpha: 1) // #7B61FF
let ruledColor = NSColor(red: 0.820, green: 0.820, blue: 0.839, alpha: 1)// #D1D1D6
let shadowColor = NSColor(red: 0, green: 0, blue: 0, alpha: 0.30)

// MARK: - Draw at given pixel size
func drawIcon(size: Int) -> NSImage {
    let s = CGFloat(size)
    let image = NSImage(size: NSSize(width: s, height: s))
    image.lockFocus()
    defer { image.unlockFocus() }

    guard let ctx = NSGraphicsContext.current?.cgContext else { return image }

    // Flip coordinate system so Y=0 is top-left (easier to reason about)
    ctx.translateBy(x: 0, y: s)
    ctx.scaleBy(x: 1, y: -1)

    // -- Background rounded square --
    let cornerRadius = s * 0.22
    let bgPath = CGPath(roundedRect: CGRect(x: 0, y: 0, width: s, height: s),
                        cornerWidth: cornerRadius, cornerHeight: cornerRadius,
                        transform: nil)
    ctx.addPath(bgPath)
    ctx.setFillColor(bgColor.cgColor)
    ctx.fillPath()

    // -- Document shadow --
    let docX = s * 0.265
    let docY = s * 0.195
    let docW = s * 0.460
    let docH = s * 0.580
    let docCorner = s * 0.030
    let shadowOffset: CGFloat = s * 0.010

    let shadowPath = CGPath(roundedRect: CGRect(x: docX + shadowOffset,
                                                y: docY + shadowOffset,
                                                width: docW, height: docH),
                            cornerWidth: docCorner, cornerHeight: docCorner,
                            transform: nil)
    ctx.addPath(shadowPath)
    ctx.setFillColor(shadowColor.cgColor)
    ctx.fillPath()

    // -- Document --
    let docPath = CGPath(roundedRect: CGRect(x: docX, y: docY, width: docW, height: docH),
                         cornerWidth: docCorner, cornerHeight: docCorner,
                         transform: nil)
    ctx.addPath(docPath)
    ctx.setFillColor(docColor.cgColor)
    ctx.fillPath()

    // -- Ruled lines (above scan line) --
    let lineX = docX + docW * 0.15
    let lineW1 = docW * 0.70
    let lineW2 = docW * 0.57
    let ruleH = max(1, s * 0.010)

    for (yFrac, w) in [(0.315, lineW1), (0.365, lineW2)] {
        let ry = docY + docH * yFrac
        ctx.setFillColor(ruledColor.withAlphaComponent(0.8).cgColor)
        ctx.fill(CGRect(x: lineX, y: ry, width: w, height: ruleH))
    }

    // -- Ruled lines (below scan line) --
    for (yFrac, w, alpha) in [(0.565, lineW1 * 0.88, 0.8),
                               (0.615, lineW1 * 0.62, 0.6),
                               (0.665, lineW1 * 0.75, 0.6)] {
        let ry = docY + docH * CGFloat(yFrac)
        ctx.setFillColor(ruledColor.withAlphaComponent(CGFloat(alpha)).cgColor)
        ctx.fill(CGRect(x: lineX, y: ry, width: CGFloat(w), height: ruleH))
    }

    // -- Scan line glow --
    let scanY = docY + docH * 0.455
    let glowH = max(2, s * 0.040)
    let glowPath = CGPath(roundedRect: CGRect(x: docX, y: scanY - glowH * 0.5,
                                              width: docW, height: glowH),
                          cornerWidth: glowH * 0.5, cornerHeight: glowH * 0.5,
                          transform: nil)
    ctx.addPath(glowPath)
    ctx.setFillColor(lineColor.withAlphaComponent(0.30).cgColor)
    ctx.fillPath()

    // -- Scan line core --
    let coreH = max(1, s * 0.015)
    let corePath = CGPath(roundedRect: CGRect(x: docX, y: scanY - coreH * 0.5,
                                              width: docW, height: coreH),
                          cornerWidth: coreH * 0.5, cornerHeight: coreH * 0.5,
                          transform: nil)
    ctx.addPath(corePath)
    ctx.setFillColor(lineColor.cgColor)
    ctx.fillPath()

    return image
}

// MARK: - Save PNG
func savePNG(_ image: NSImage, to path: String) {
    guard let tiff = image.tiffRepresentation,
          let bitmap = NSBitmapImageRep(data: tiff),
          let png = bitmap.representation(using: .png, properties: [:]) else {
        print("ERROR: could not encode PNG for \(path)")
        exit(1)
    }
    do {
        try png.write(to: URL(fileURLWithPath: path))
    } catch {
        print("ERROR writing \(path): \(error)")
        exit(1)
    }
}

// MARK: - Main
try FileManager.default.createDirectory(atPath: outputDir,
    withIntermediateDirectories: true)

for size in sizes {
    let img = drawIcon(size: size)
    // @1x
    let path1x = "\(outputDir)/icon_\(size)x\(size).png"
    savePNG(img, to: path1x)
    print("Wrote \(path1x)")

    // @2x (for sizes that have a 2x variant in .iconset)
    if size <= 512 {
        let img2x = drawIcon(size: size * 2)
        let path2x = "\(outputDir)/icon_\(size)x\(size)@2x.png"
        savePNG(img2x, to: path2x)
        print("Wrote \(path2x)")
    }
}

print("Done. Run: iconutil -c icns Assets/AppIcon.iconset -o Assets/AppIcon.icns")
