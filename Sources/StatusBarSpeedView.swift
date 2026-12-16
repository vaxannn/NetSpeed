import AppKit
import QuartzCore

/// Pure `CALayer`-backed fixed-size Menu Bar speed renderer.
/// Updates `CALayer.contents` directly inside a disabled-actions `CATransaction` instead of
/// mutating `NSStatusBarButton.image` or invalidating AppKit constraints — keeping native
/// macOS menu bar click highlighting while eliminating `WindowServer` constraint log spam.
@MainActor
final class StatusBarSpeedRenderer {
    static let fixedWidth: CGFloat = 78
    static let fixedHeight: CGFloat = 22

    private var lastUploadText: String = ""
    private var lastDownloadText: String = ""
    private var lastUploadActive: Bool = false
    private var lastDownloadActive: Bool = false
    private var lastConnected: Bool = true
    private var lastColoredArrows: Bool = true
    private var lastIsDark: Bool?
    private var lastScale: CGFloat = 0

    private let arrowFont = NSFont.systemFont(ofSize: 8.5, weight: .bold)
    private let speedFont = NSFont.monospacedDigitSystemFont(ofSize: 9.2, weight: .medium)
    private let rightAlignedStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.alignment = .right
        style.lineBreakMode = .byClipping
        return style
    }()

    /// Renders a crisp Retina `CGImage` ONLY when text, state, scale, or appearance actually changed.
    func renderCGImageIfNeeded(
        uploadText: String,
        downloadText: String,
        uploadActive: Bool,
        downloadActive: Bool,
        isConnected: Bool,
        coloredArrows: Bool,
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
        lastIsDark = isDark
        lastScale = effectiveScale

        let pxWidth = Int((Self.fixedWidth * effectiveScale).rounded())
        let pxHeight = Int((Self.fixedHeight * effectiveScale).rounded())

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
        rep.size = NSSize(width: Self.fixedWidth, height: Self.fixedHeight)

        NSGraphicsContext.saveGraphicsState()
        guard let gctx = NSGraphicsContext(bitmapImageRep: rep) else {
            NSGraphicsContext.restoreGraphicsState()
            return nil
        }
        NSGraphicsContext.current = gctx

        let baseAlpha: CGFloat = isConnected ? 1.0 : 0.45
        let baseLabel: NSColor = isDark ? .white : .black

        let primaryText = baseLabel.withAlphaComponent(0.95 * baseAlpha)
        let secondaryText = baseLabel.withAlphaComponent(0.74 * baseAlpha)

        let upArrowColor: NSColor
        let downArrowColor: NSColor
        if coloredArrows && isConnected {
            upArrowColor = isDark
                ? NSColor(calibratedRed: 167/255, green: 139/255, blue: 250/255, alpha: uploadActive ? 1.0 : 0.68)
                : NSColor(calibratedRed: 118/255, green: 74/255, blue: 224/255, alpha: uploadActive ? 1.0 : 0.72)
            downArrowColor = isDark
                ? NSColor(calibratedRed: 50/255, green: 213/255, blue: 255/255, alpha: downloadActive ? 1.0 : 0.72)
                : NSColor(calibratedRed: 0/255, green: 122/255, blue: 220/255, alpha: downloadActive ? 1.0 : 0.76)
        } else {
            upArrowColor = secondaryText
            downArrowColor = primaryText
        }

        let midY = Self.fixedHeight * 0.5
        let upArrowRect = NSRect(x: 2, y: midY - 0.3, width: 10, height: 11)
        let upTextRect = NSRect(x: 11, y: midY - 0.5, width: Self.fixedWidth - 13, height: 11)

        let downArrowRect = NSRect(x: 2, y: midY - 10.5, width: 10, height: 11)
        let downTextRect = NSRect(x: 11, y: midY - 10.7, width: Self.fixedWidth - 13, height: 11)

        let upArrowAttrs: [NSAttributedString.Key: Any] = [
            .font: arrowFont,
            .foregroundColor: upArrowColor
        ]
        let downArrowAttrs: [NSAttributedString.Key: Any] = [
            .font: arrowFont,
            .foregroundColor: downArrowColor
        ]
        let upTextAttrs: [NSAttributedString.Key: Any] = [
            .font: speedFont,
            .foregroundColor: uploadActive ? primaryText : secondaryText,
            .paragraphStyle: rightAlignedStyle
        ]
        let downTextAttrs: [NSAttributedString.Key: Any] = [
            .font: speedFont,
            .foregroundColor: primaryText,
            .paragraphStyle: rightAlignedStyle
        ]

        ("↑" as NSString).draw(in: upArrowRect, withAttributes: upArrowAttrs)
        (uploadText as NSString).draw(in: upTextRect, withAttributes: upTextAttrs)

        ("↓" as NSString).draw(in: downArrowRect, withAttributes: downArrowAttrs)
        (downloadText as NSString).draw(in: downTextRect, withAttributes: downTextAttrs)

        NSGraphicsContext.restoreGraphicsState()
        return rep.cgImage
    }
}
