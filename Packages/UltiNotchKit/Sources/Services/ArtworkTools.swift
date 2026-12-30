import AppKit
import ImageIO
import NotchCore
import SwiftUI

@MainActor
public enum ArtworkTools {
    /// One lively colour from an artwork image, readable on black.
    public static func accent(of image: NSImage) -> Color? {
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn, let c = accentColor(rgba: pixels) else { return nil }
        return Color(red: c.red, green: c.green, blue: c.blue)
    }

    /// Players hand over covers of up to 3000 points. Drawing those again for each frame while the
    /// notch opens is what made it stutter, so keep one of the size that's shown.
    public static func cover(_ data: Data) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 400,
              ] as CFDictionary) else { return NSImage(data: data) }
        return NSImage(cgImage: small, size: .zero)
    }

    private static var icons: [String: NSImage] = [:]

    /// Kept, because views ask each time they're drawn and macOS looks it up on disk.
    public static func appIcon(bundleID: String?) -> NSImage? {
        guard let bundleID else { return nil }
        if let icon = icons[bundleID] { return icon }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icons[bundleID] = icon
        return icon
    }

    /// "Spotify", "Safari".
    public static func appName(bundleID: String?) -> String? {
        if let player = bundleID.flatMap(PlayerScript.Player.init) { return player.name }
        guard let bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }
}
