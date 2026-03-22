# Scannex Logo — Design Document

**Date:** 2026-03-22
**Status:** Approved

## Overview

Add a logo to Scannex across three surfaces: app icon, in-app header, and README.

## Visual Design

**Style:** Minimal & modern
**Metaphor:** Scanner beam sweeping across a document
**Palette:** Dark background with indigo/purple accent

### Spec

| Element | Detail |
|---------|--------|
| Icon background | macOS rounded square, `#1C1C1E` (near-black) |
| Document | White rectangle, centered, slight shadow to imply paper |
| Scan line | 2px horizontal line at ~40% from top, `#7B61FF` (indigo), soft glow |
| Wordmark | "Scannex" in system sans-serif, medium weight (README + in-app only) |

## Deliverables

1. **`Assets/logo.svg`** — master vector, transparent background; used in README and in-app header
2. **`Assets/AppIcon.iconset/`** — PNG exports at all required macOS sizes (16→1024px)
3. **`Assets/AppIcon.icns`** — compiled icon bundle for the app
4. **`Makefile`** — updated `install` target to copy `AppIcon.icns` into the app bundle's `Resources/`
5. **`README.md`** — logo image added near the top

## Implementation Steps

1. Generate `logo.svg` programmatically (Python or shell with SVG string)
2. Render PNG sizes from SVG using `rsvg-convert` or `qlmanage`/`sips`
3. Run `iconutil -c icns` to produce `AppIcon.icns`
4. Update Makefile `install` target to copy the icon
5. Update README to embed the logo
6. Commit all assets and changes
