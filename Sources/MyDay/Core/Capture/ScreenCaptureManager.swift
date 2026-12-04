import Foundation
import AppKit
import CoreGraphics
import ScreenCaptureKit

public final class ScreenCaptureManager: @unchecked Sendable {
    public static let shared = ScreenCaptureManager()

    public init() {}

    /// Checks if screen capture permission is granted.
    public func checkPermission() -> Bool {
        if CGPreflightScreenCaptureAccess() {
            return true
        }
        // Fallback probe: on macOS, CGPreflight can report false even when permission was enabled
        // until the process is restarted, or when ScreenCaptureKit is active.
        if let img = CGDisplayCreateImage(CGMainDisplayID()), img.width > 0 {
            return true
        }
        return false
    }

    /// Asynchronous verification using modern ScreenCaptureKit
    public func verifyPermissionAsync() async -> Bool {
        if checkPermission() {
            return true
        }
        if #available(macOS 14.0, *) {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                return !content.displays.isEmpty
            } catch {
                return false
            }
        }
        return false
    }

    /// Requests screen capture permission prompt.
    public func requestPermission() {
        CGRequestScreenCaptureAccess()
    }

    static func selectDisplay(
        from displays: [(id: CGDirectDisplayID, bounds: CGRect)],
        windowBounds: CGRect?,
        cursor: CGPoint?,
        mainID: CGDirectDisplayID
    ) -> CGDirectDisplayID {
        var bestID: CGDirectDisplayID?
        var bestArea: CGFloat = 0
        if let windowBounds {
            for display in displays {
                let overlap = display.bounds.intersection(windowBounds)
                guard !overlap.isEmpty else { continue }
                let area = overlap.width * overlap.height
                if area > bestArea || (area == bestArea && display.id == mainID) {
                    bestID = display.id
                    bestArea = area
                }
            }
        }
        if let bestID { return bestID }
        if let cursor, let display = displays.first(where: { $0.bounds.contains(cursor) }) {
            return display.id
        }
        return mainID
    }

    func captureDisplay(for context: WindowContext, maxWidth: Int = 2560) async -> (image: CGImage, displayID: CGDirectDisplayID)? {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return nil }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return nil }
        let displayID = Self.selectDisplay(
            from: ids.prefix(Int(count)).map { ($0, CGDisplayBounds($0)) },
            windowBounds: context.windowBounds,
            cursor: CGEvent(source: nil)?.location,
            mainID: CGMainDisplayID()
        )
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            if let display = content.displays.first(where: { $0.displayID == displayID }) {
                let filter = SCContentFilter(display: display, excludingWindows: [])
                let config = SCStreamConfiguration()

                let scale = min(1.0, Double(maxWidth) / Double(display.width))
                config.width = Int(Double(display.width) * scale)
                config.height = Int(Double(display.height) * scale)
                config.pixelFormat = kCVPixelFormatType_32BGRA
                config.showsCursor = false

                let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                return (image, displayID)
            }
        } catch {
            // Retry the same display with Core Graphics.
        }
        return CGDisplayCreateImage(displayID).map { ($0, displayID) }
    }
}
