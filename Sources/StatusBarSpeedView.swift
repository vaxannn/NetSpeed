import AppKit
import CoreText
import QuartzCore

/// Pure `CALayer`-backed responsive Menu Bar speed renderer.
/// Uses CoreText baseline stacking and crisp vector arrows so `↑` / `↓` hug the active
/// speed numbers tightly with zero wasted dead space, scales cleanly across user-selected
/// font sizes, and updates `CALayer.contents` directly inside a disabled-actions
/// `CATransaction` (eliminating `WindowServer` constraint log spam).
@MainActor
final class StatusBarSpeedRenderer {
    static let canvasHeight: CGFloat = 26

    private var lastUploadText: String = ""
    private var lastDownloadText: String = ""
    private var lastUploadActive: Bool = false
    private var lastDownloadActive: Bool = false
    private var lastConnected: Bool = true
    private var lastColoredArrows: Bool = true
    private var lastFontSize: CGFloat = 0
    private var lastWidth: CGFloat = 0
    private var lastIsDark: Bool?
    private var lastScale: CGFloat = 0

    private var cachedFontSize: CGFloat = 0
    private var cachedSpeedFont: NSFont = NSFont.monospacedDigitSystemFont(ofSize: 11.0, weight: .medium)

    static func arrowMetrics(for fontSize: CGFloat) -> (width: CGFloat, height: CGFloat, gap: CGFloat) {
        let h = max(6.0, (fontSize * 0.66).rounded(.toNearestOrEven))
        let w = max(5.0, (h * 0.72).rounded(.toNearestOrEven))
        let gap = max(3.5, (fontSize * 0.34).rounded(.toNearestOrEven))
        return (w, h, gap)
    }

    /// Computes a tight, responsive status item width tailored to the chosen font size and unit mode.
    static func requiredWidth(fontSize: CGFloat, unitMode: NetSpeedUnitMode) -> CGFloat {
        let font = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .medium)
        let refString = (unitMode == .bits) ? "99.9 Mbps" : "99.9 MB/s"
        let refLine = CTLineCreateWithAttributedString(
            NSAttributedString(string: refString, attributes: [.font: font])
        )
        let refTextWidth = ceil(CGFloat(CTLineGetTypographicBounds(refLine, nil, nil, nil)))
        let arrow = arrowMetrics(for: fontSize)
        return ceil(2.0 + arrow.width + arrow.gap + refTextWidth + 2.0)
    }

    private func speedFont(for size: CGFloat) -> NSFont {
        if cachedFontSize != size {
            cachedFontSize = size
            cachedSpeedFont = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .medium)
        }
        return cachedSpeedFont
    }

    /// Renders a crisp Retina `CGImage` ONLY when text, font size, width, state, scale, or appearance changed.
    func renderCGImageIfNeeded(
        uploadText: String,
        downloadText: String,
        uploadActive: Bool,
        downloadActive: Bool,
        isConnected: Bool,
        coloredArrows: Bool,
        fontSize: CGFloat,
        width: CGFloat,
        appearance: NSAppearance,
        scale: CGFloat
    ) -> CGImage? {
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let effectiveScale = max(1.0, scale)

        guard uploadText != lastUploadText
                || downloadText != lastDownloadText
                || uploadActive != lastUploadActive
                || downloadActive != lastDownloadActive
                || isConnected != lastConnected
                || coloredArrows != lastColoredArrows
                || fontSize != lastFontSize
                || width != lastWidth
                || lastIsDark != isDark
                || lastScale != effectiveScale else {
            return nil
        }

        lastUploadText = uploadText
        lastDownloadText = downloadText
        lastUploadActive = uploadActive
        lastDownloadActive = downloadActive
        lastConnected = isConnected
        lastColoredArrows = coloredArrows
        lastFontSize = fontSize
        lastWidth = width
        lastIsDark = isDark
        lastScale = effectiveScale

        let canvasH = Self.canvasHeight
        let pxWidth = Int((width * effectiveScale).rounded())
        let pxHeight = Int((canvasH * effectiveScale).rounded())

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pxWidth,
            pixelsHigh: pxHeight,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }
        rep.size = NSSize(width: width, height: canvasH)

        NSGraphicsContext.saveGraphicsState()
        guard let gctx = NSGraphicsContext(bitmapImageRep: rep) else {
            NSGraphicsContext.restoreGraphicsState()
            return nil
        }
        NSGraphicsContext.current = gctx
        let ctx = gctx.cgContext
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.setAllowsFontSmoothing(true)
        ctx.setShouldSmoothFonts(true)

        let baseAlpha: CGFloat = isConnected ? 1.0 : 0.45
        let baseLabel: NSColor = isDark ? .white : .black

        let primaryText = baseLabel.withAlphaComponent(0.96 * baseAlpha)
        let secondaryText = baseLabel.withAlphaComponent(0.76 * baseAlpha)

        let upArrowColor: NSColor
        let downArrowColor: NSColor
        if coloredArrows && isConnected {
            upArrowColor = isDark
                ? NSColor(calibratedRed: 167/255, green: 139/255, blue: 250/255, alpha: uploadActive ? 1.0 : 0.78)
                : NSColor(calibratedRed: 118/255, green: 74/255, blue: 224/255, alpha: uploadActive ? 1.0 : 0.80)
            downArrowColor = isDark
                ? NSColor(calibratedRed: 50/255, green: 213/255, blue: 255/255, alpha: downloadActive ? 1.0 : 0.82)
                : NSColor(calibratedRed: 0/255, green: 122/255, blue: 220/255, alpha: downloadActive ? 1.0 : 0.84)
        } else {
            upArrowColor = secondaryText
            downArrowColor = primaryText
        }

        let font = speedFont(for: fontSize)
        let upLine = CTLineCreateWithAttributedString(NSAttributedString(
            string: uploadText,
            attributes: [.font: font, .foregroundColor: uploadActive ? primaryText : secondaryText]
        ))
        let dnLine = CTLineCreateWithAttributedString(NSAttributedString(
            string: downloadText,
            attributes: [.font: font, .foregroundColor: primaryText]
        ))

        let upW = CGFloat(CTLineGetTypographicBounds(upLine, nil, nil, nil))
        let dnW = CGFloat(CTLineGetTypographicBounds(dnLine, nil, nil, nil))
        let maxTextW = max(upW, dnW)

        let arrow = Self.arrowMetrics(for: fontSize)
        let availableForGap = width - 2.0 - arrow.width - maxTextW
        let effectiveGap = max(2.0, min(arrow.gap, availableForGap))
        let contentW = arrow.width + effectiveGap + maxTextW

        // Center the snug [arrows + gap + speed text] block horizontally inside the tight container
        let blockStartX = max(1.0, floor((width - contentW) * 0.5))
        let textRightX = min(width - 1.0, blockStartX + contentW)
        let arrowCenterX = blockStartX + arrow.width * 0.5

        // Exact cap-height vertical stacking with clean separation
        let capH = font.capHeight
        let lineGap = max(2.4, min(3.2, fontSize * 0.25))
        let totalVisualH = capH * 2.0 + lineGap
        let dnBaseline = ((canvasH - totalVisualH) * 0.5).rounded(.toNearestOrEven)
        let upBaseline = dnBaseline + capH + lineGap

        // Draw crisp vector arrows optically centered on each row's cap height
        drawVectorArrow(
            in: ctx,
            isUp: true,
            centerX: arrowCenterX,
            centerY: upBaseline + capH * 0.5,
            width: arrow.width,
            height: arrow.height,
            color: upArrowColor
        )
        drawVectorArrow(
            in: ctx,
            isUp: false,
            centerX: arrowCenterX,
            centerY: dnBaseline + capH * 0.5,
            width: arrow.width,
            height: arrow.height,
            color: downArrowColor
        )

        // Draw right-aligned tabular speed strings directly against the arrows
        ctx.textPosition = CGPoint(x: textRightX - upW, y: upBaseline)
        CTLineDraw(upLine, ctx)

        ctx.textPosition = CGPoint(x: textRightX - dnW, y: dnBaseline)
        CTLineDraw(dnLine, ctx)

        NSGraphicsContext.restoreGraphicsState()
        return rep.cgImage
    }

    private func drawVectorArrow(
        in ctx: CGContext,
        isUp: Bool,
        centerX: CGFloat,
        centerY: CGFloat,
        width: CGFloat,
        height: CGFloat,
        color: NSColor
    ) {
        ctx.saveGState()
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(max(1.15, height * 0.175))
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        let halfH = height * 0.5
        let halfW = width * 0.46
        let headH = height * 0.38

        let topY = centerY + halfH
        let botY = centerY - halfH

        // Vertical shaft
        ctx.move(to: CGPoint(x: centerX, y: botY))
        ctx.addLine(to: CGPoint(x: centerX, y: topY))
        ctx.strokePath()

        // Crisp chevron head
        if isUp {
            ctx.move(to: CGPoint(x: centerX - halfW, y: topY - headH))
            ctx.addLine(to: CGPoint(x: centerX, y: topY))
            ctx.addLine(to: CGPoint(x: centerX + halfW, y: topY - headH))
        } else {
            ctx.move(to: CGPoint(x: centerX - halfW, y: botY + headH))
            ctx.addLine(to: CGPoint(x: centerX, y: botY))
            ctx.addLine(to: CGPoint(x: centerX + halfW, y: botY + headH))
        }
        ctx.strokePath()
        ctx.restoreGState()
    }
}
