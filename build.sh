#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$DIR"

BUILD_DIR="$DIR/build"
APP_BUNDLE="$BUILD_DIR/NetSpeed.app"
ICON_SRC="$DIR/Resources/NetSpeedLogo.png"
ICNS_OUT="$DIR/Resources/AppIcon.icns"

mkdir -p "$BUILD_DIR"

# 1. Generate macOS Apple HIG rounded-squircle Retina AppIcon.icns if needed
if [ -f "$ICON_SRC" ] && [ ! -f "$ICNS_OUT" ]; then
    echo "🎨 Generating macOS Retina AppIcon.icns..."
    ICONSET="$BUILD_DIR/AppIcon.iconset"
    rm -rf "$ICONSET"
    mkdir -p "$ICONSET"

    # Frame the 1024x1024 logo into an Apple HIG macOS squircle (824x824 centered + drop shadow)
    SQUIRCLE_1024="$BUILD_DIR/icon_squircle_1024.png"
    swift - "$ICON_SRC" "$SQUIRCLE_1024" << 'SWIFT'
import AppKit
import CoreGraphics

let srcPath = CommandLine.arguments[1]
let dstPath = CommandLine.arguments[2]
guard let srcImg = NSImage(contentsOfFile: srcPath),
      let cgSrc = srcImg.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fputs("Failed to load source icon\n", stderr)
    exit(1)
}

let size: CGFloat = 1024
let inset: CGFloat = 100 // Apple HIG ~10% margin -> 824x824 inner icon
let innerRect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
let radius: CGFloat = innerRect.width * 0.2237

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(size),
    pixelsHigh: Int(size),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else { exit(1) }

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
ctx.interpolationQuality = .high

let clipPath = NSBezierPath(roundedRect: innerRect, xRadius: radius, yRadius: radius)

// Subtle macOS icon drop shadow
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 34, color: NSColor.black.withAlphaComponent(0.38).cgColor)
NSColor.black.setFill()
clipPath.fill()
ctx.restoreGState()

// Draw clipped icon image
ctx.saveGState()
clipPath.addClip()
ctx.draw(cgSrc, in: innerRect)

// Crisp whisper-thin glass rim stroke
NSColor.white.withAlphaComponent(0.14).setStroke()
clipPath.lineWidth = 3.0
clipPath.stroke()
ctx.restoreGState()

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try png.write(to: URL(fileURLWithPath: dstPath))
SWIFT

    for spec in "16:icon_16x16.png" "32:icon_16x16@2x.png" "32:icon_32x32.png" "64:icon_32x32@2x.png" \
                "128:icon_128x128.png" "256:icon_128x128@2x.png" "256:icon_256x256.png" "512:icon_256x256@2x.png" \
                "512:icon_512x512.png" "1024:icon_512x512@2x.png"; do
        px="${spec%%:*}"
        name="${spec##*:}"
        sips -z "$px" "$px" "$SQUIRCLE_1024" --out "$ICONSET/$name" >/dev/null
    done
    iconutil -c icns "$ICONSET" -o "$ICNS_OUT"
    rm -rf "$ICONSET" "$SQUIRCLE_1024"
fi

# 2. Compile native Apple Silicon release binary
echo "🔨 Compiling NetSpeed (arm64, Swift optimized release)..."
swiftc -O -whole-module-optimization \
    -target arm64-apple-macos14.0 \
    -framework AppKit \
    -framework CoreText \
    -framework SwiftUI \
    -framework Network \
    -framework SystemConfiguration \
    -framework ServiceManagement \
    Sources/NetSpeedMonitor.swift \
    Sources/StatusBarSpeedView.swift \
    Sources/NetSpeedPopoverView.swift \
    Sources/NetSpeedApp.swift \
    -o "$BUILD_DIR/NetSpeed"

# 3. Assemble NetSpeed.app bundle
echo "📦 Bundling NetSpeed.app..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$BUILD_DIR/NetSpeed" "$APP_BUNDLE/Contents/MacOS/NetSpeed"
cp "$DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
cp "$ICNS_OUT" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"

# Include crisp 64x64 logo for the popover header (tiny footprint ~5 KB)
sips -z 64 64 "$ICON_SRC" --out "$APP_BUNDLE/Contents/Resources/NetSpeedLogo.png" >/dev/null

# Ad-hoc codesign cleanly so macOS SMAppService / Gatekeeper / LaunchServices are happy
codesign --force --deep --sign - "$APP_BUNDLE"

# 4. Install to /Applications/NetSpeed.app
echo "🚀 Installing to /Applications/NetSpeed.app..."
killall NetSpeed 2>/dev/null || true
sleep 0.3
rm -rf "/Applications/NetSpeed.app"
cp -R "$APP_BUNDLE" "/Applications/NetSpeed.app"
touch "/Applications/NetSpeed.app"

echo "✅ NetSpeed.app built and installed to /Applications/NetSpeed.app"
