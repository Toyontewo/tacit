import AppKit
@preconcurrency import ScreenCaptureKit

/// Checks whether overlay windows really are hidden from screen capture on this Mac.
///
/// Shows two small squares the way the overlay is shown: a magenta one with the overlay's
/// sharing setting and a green control that is always shareable. It then captures that area
/// through ScreenCaptureKit, the API Zoom, Chrome and macOS screen recording use.
/// Green missing means the capture itself failed, so the result is inconclusive, never a false pass.
@MainActor
enum ShareExclusionChecker {
    static func run(hideFromSharing: Bool) async -> OverlayModel.ShareCheck {
        guard CGPreflightScreenCaptureAccess() else { return .needsPermission }
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return .inconclusive("no screen found") }

        let side: CGFloat = 40
        let origin = NSPoint(x: screen.visibleFrame.minX + 12, y: screen.visibleFrame.minY + 12)
        let probe = makeSquare(
            NSRect(origin: origin, size: NSSize(width: side, height: side)), color: .magenta, hidden: hideFromSharing
        )
        let control = makeSquare(
            NSRect(x: origin.x + side + 12, y: origin.y, width: side, height: side), color: .green, hidden: false
        )
        defer {
            probe.orderOut(nil)
            control.orderOut(nil)
        }
        // Give the window server a moment to composite the new windows.
        try? await Task.sleep(for: .milliseconds(300))

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let screenNumber = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            guard let display = content.displays.first(where: { $0.displayID == screenNumber?.uint32Value }) else {
                return .inconclusive("couldn't find this display in ScreenCaptureKit")
            }

            let region = NSRect(x: origin.x - 6, y: origin.y - 6, width: side * 2 + 24, height: side + 12)
            let config = SCStreamConfiguration()
            // ScreenCaptureKit uses display-local points with the origin at the top left.
            config.sourceRect = CGRect(
                x: region.minX - screen.frame.minX,
                y: screen.frame.maxY - region.maxY,
                width: region.width,
                height: region.height
            )
            config.width = Int(region.width * 2)
            config.height = Int(region.height * 2)
            config.showsCursor = false

            let filter = SCContentFilter(display: display, excludingWindows: [])
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            let counts = colorCounts(in: image)

            guard counts.green > 200 else {
                return .inconclusive("the capture didn't show a normal window either")
            }
            return counts.magenta > 200 ? .visible(.now) : .hidden(.now)
        } catch {
            return .inconclusive(error.localizedDescription)
        }
    }

    private static func makeSquare(_ frame: NSRect, color: NSColor, hidden: Bool) -> OverlayPanel {
        let panel = OverlayPanel()
        let view = NSView(frame: NSRect(origin: .zero, size: frame.size))
        view.wantsLayer = true
        view.layer?.backgroundColor = color.cgColor
        panel.contentView = view
        panel.isOpaque = true
        panel.applySharing(hidden: hidden)
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
        return panel
    }

    /// Counts strongly magenta and strongly green pixels. Tolerant of colour-space shifts.
    static func colorCounts(in image: CGImage) -> (magenta: Int, green: Int) {
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return (0, 0) }

        var magenta = 0, green = 0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = pixels[i], g = pixels[i + 1], b = pixels[i + 2]
            if r > 180, g < 100, b > 180 { magenta += 1 }
            if r < 100, g > 150, b < 100 { green += 1 }
        }
        return (magenta, green)
    }
}
