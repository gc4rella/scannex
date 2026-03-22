# Logo Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Generate the Scannex logo as SVG + app icon (.icns) and wire it into the app bundle, README, and in-app header.

**Architecture:** A standalone Swift script (`scripts/generate_icon.swift`) uses CoreGraphics to render the icon at all required sizes, writes them into `Assets/AppIcon.iconset/`, and then `iconutil` compiles the `.icns`. The SVG is a hand-crafted file used only for the README and in-app header. The Makefile `install` target is updated to copy the icon into the bundle.

**Tech Stack:** Swift (CoreGraphics, AppKit), `iconutil` (macOS built-in), `make`

---

### Task 1: Create Assets directory and SVG logo

**Files:**
- Create: `Assets/logo.svg`

**Step 1: Create the Assets directory and write the SVG**

```bash
mkdir -p Assets
```

Write `Assets/logo.svg` with this exact content:

```xml
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 200" width="200" height="200">
  <!-- Background: dark rounded square -->
  <rect width="200" height="200" rx="44" ry="44" fill="#1C1C1E"/>

  <!-- Document: white rectangle with subtle shadow -->
  <rect x="54" y="38" width="92" height="116" rx="6" ry="6"
        fill="rgba(0,0,0,0.35)"/>
  <rect x="52" y="36" width="92" height="116" rx="6" ry="6"
        fill="#F5F5F7"/>

  <!-- Scan line glow (soft indigo blur) -->
  <rect x="52" y="89" width="92" height="8" rx="4" ry="4"
        fill="#7B61FF" opacity="0.3"/>
  <!-- Scan line core -->
  <rect x="52" y="91" width="92" height="3" rx="1.5" ry="1.5"
        fill="#7B61FF"/>

  <!-- Subtle document lines (ruled paper feel) -->
  <rect x="66" y="60" width="64" height="2" rx="1" fill="#D1D1D6" opacity="0.8"/>
  <rect x="66" y="70" width="52" height="2" rx="1" fill="#D1D1D6" opacity="0.8"/>
  <rect x="66" y="110" width="56" height="2" rx="1" fill="#D1D1D6" opacity="0.8"/>
  <rect x="66" y="120" width="40" height="2" rx="1" fill="#D1D1D6" opacity="0.6"/>
  <rect x="66" y="130" width="48" height="2" rx="1" fill="#D1D1D6" opacity="0.6"/>
</svg>
```

**Step 2: Verify the file exists**

```bash
ls -lh Assets/logo.svg
```
Expected: file ~1KB

**Step 3: Commit**

```bash
git add Assets/logo.svg
git commit -m "feat: add Scannex SVG logo"
```

---

### Task 2: Write the icon generation Swift script

**Files:**
- Create: `scripts/generate_icon.swift`

**Step 1: Create the scripts directory**

```bash
mkdir -p scripts
```

**Step 2: Write `scripts/generate_icon.swift`**

```swift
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
```

**Step 3: Make it executable**

```bash
chmod +x scripts/generate_icon.swift
```

**Step 4: Commit**

```bash
git add scripts/generate_icon.swift
git commit -m "feat: add icon generation Swift script"
```

---

### Task 3: Run the script and compile the .icns

**Files:**
- Create: `Assets/AppIcon.iconset/` (generated)
- Create: `Assets/AppIcon.icns` (compiled)

**Step 1: Run the generation script**

```bash
swift scripts/generate_icon.swift
```
Expected output: lines like `Wrote Assets/AppIcon.iconset/icon_16x16.png` for each size, ending with the `Done.` message.

**Step 2: Compile the iconset into .icns**

```bash
iconutil -c icns Assets/AppIcon.iconset -o Assets/AppIcon.icns
```
Expected: no output, exit 0.

**Step 3: Verify the .icns exists**

```bash
ls -lh Assets/AppIcon.icns
```
Expected: file ~200–600 KB

**Step 4: Commit**

```bash
git add Assets/
git commit -m "feat: generate AppIcon.icns from Swift script"
```

---

### Task 4: Update Makefile to bundle the icon

**Files:**
- Modify: `Makefile` (the `install` target, around line 25–35)

**Step 1: Read the current install target in the Makefile**

Open `Makefile` and locate the line:
```makefile
@# Copy executable
```

**Step 2: Add icon copy after the Resources mkdir line**

Find this line (already present):
```makefile
@mkdir -p "$(APP_BUNDLE)/Contents/Resources"
```

Add immediately after it:
```makefile
@# Copy app icon
@if [ -f Assets/AppIcon.icns ]; then \
    cp Assets/AppIcon.icns "$(APP_BUNDLE)/Contents/Resources/AppIcon.icns"; \
fi
```

**Step 3: Build and reinstall to verify the icon appears in the Dock**

```bash
make install
```
Expected: builds, installs, and the app icon should now appear in `/Applications/Smart Scan.app/Contents/Resources/AppIcon.icns`.

Verify:
```bash
ls -lh "/Applications/Smart Scan.app/Contents/Resources/"
```
Expected: `AppIcon.icns` listed.

**Step 4: Commit**

```bash
git add Makefile
git commit -m "feat: bundle AppIcon.icns in app install target"
```

---

### Task 5: Add logo to README

**Files:**
- Modify: `README.md` (top of file)

**Step 1: Add logo image and badge to README**

Open `README.md`. Insert the following block between line 1 (`# Smart Scan`) and line 3 (`Smart Scan is a macOS...`):

```markdown

<p align="center">
  <img src="Assets/logo.svg" alt="Scannex logo" width="120"/>
</p>

```

**Step 2: Verify visually**

```bash
open README.md
```
(Optional — just confirm no syntax errors.)

**Step 3: Commit**

```bash
git add README.md
git commit -m "docs: add logo to README"
```

---

### Task 6: Push all changes

**Step 1: Push to remote**

```bash
git push
```

Expected: all commits pushed to `origin/main`.

---

## Verification Checklist

- [ ] `Assets/logo.svg` renders correctly in a browser/preview
- [ ] `Assets/AppIcon.icns` exists and is > 100 KB
- [ ] After `make install`, the Dock shows the Scannex icon (may need `killall Dock` to refresh)
- [ ] README shows the logo on GitHub
