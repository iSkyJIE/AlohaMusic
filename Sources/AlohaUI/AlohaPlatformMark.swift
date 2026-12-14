// Ported from Coda 0.1.6 (575e364)
// `Sources/Coda/DesignSystem/PlatformMark.swift:1-164`
// (`PlatformGlyph` + `PlatformMark`), verbatim apart from
// taking the source id/glyph/short name directly instead of
// Coda's descriptor. The cover-corner marks (:185-237) live
// in AlohaPluginPlaylistCard's explore badge overlay.
import CoreText
import os
import SwiftUI

/// The platform's mark as a single-color line drawing, on a 24-point grid.
struct AlohaPlatformGlyph: Shape {
    /// The source id, its manifest glyph and short name.
    let provider: String
    var glyph: String? = nil
    var shortName: String = ""

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 24
        return Self.drawing(provider: provider, glyph: glyph, shortName: shortName).applying(
            CGAffineTransform(translationX: rect.midX - 12 * scale, y: rect.midY - 12 * scale).scaledBy(x: scale, y: scale))
    }

    private static let drawings = Dictionary(uniqueKeysWithValues: AlohaPluginProvider.legacy.map { ($0.rawValue, drawing(of: $0.rawValue)) })
    private static let parsedGlyphs = OSAllocatedUnfairLock<[String: Path]>(initialState: [:])

    /// The plugin's own mark (manifest `mark.glyph`: a path, or one
    /// character to draw in a ring), else the drawing Coda
    /// keeps for a platform its data already names, else the first letter of
    /// its short name in a ring.
    static func drawing(provider: String, glyph: String?, shortName: String) -> Path {
        if let glyph {
            if let cached = parsedGlyphs.withLock({ $0[glyph] }) { return cached }
            if let path = glyph.count == 1 ? letter(glyph) : Path(glyph), !path.isEmpty {
                parsedGlyphs.withLock { $0[glyph] = path }
                return path
            }
        }
        if let drawing = drawings[provider] { return drawing }
        // YouTube is Aloha's own platform plugin and its manifest
        // carries no glyph, so it fell through to a "Y" in a ring
        // (Jack 2026-12-13). Draw its play mark instead, wherever
        // a platform mark shows.
        if provider == "youtube" || provider == "aloha-youtube" {
            return drawing(of: "youtube")
        }
        return letter(shortName.first.map(String.init) ?? "?")
    }

    private static func letter(_ text: String) -> Path {
        var path = ring
        // Helvetica has no Chinese, Japanese or Korean; take the system's font for those.
        let helvetica = CTFontCreateWithName("Helvetica-Bold" as CFString, 12, nil)
        let font = CTFontCreateForString(helvetica, text as CFString, CFRange(location: 0, length: text.utf16.count))
        var characters = Array(text.utf16)
        var glyphs = [CGGlyph](repeating: 0, count: characters.count)
        guard !characters.isEmpty, CTFontGetGlyphsForCharacters(font, &characters, &glyphs, characters.count),
              let outline = CTFontCreatePathForGlyph(font, glyphs[0], nil) else { return path }
        let bounds = outline.boundingBoxOfPath
        var flip = CGAffineTransform(translationX: 12 - bounds.midX, y: 12 + bounds.midY).scaledBy(x: 1, y: -1)
        if let placed = outline.copy(using: &flip) { path.addPath(Path(placed)) }
        return path
    }

    private static func drawing(of provider: String) -> Path {
        let line = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
        var glyph = Path()
        switch provider {
        case "netease", "aloha-netease":
            glyph.move(17.5, 2.95)
            glyph.curve(16.85, 2.3, 16.4, 1.98, 15.55, 1.98)
            glyph.curve(13.9, 1.98, 12.95, 3.3, 13.43, 5.07)
            glyph.line(15, 10.65)
            glyph.curve(15.2, 11.45, 15.3, 11.95, 15.3, 12.57)
            glyph.curve(15.3, 14.45, 13.83, 16, 11.95, 16)
            glyph.curve(9.97, 16, 8.46, 14.5, 8.46, 12.57)
            glyph.curve(8.46, 9.5, 10.85, 7.2, 14.1, 7.2)
            glyph.curve(17.9, 7.2, 20.7, 10.05, 20.7, 13.7)
            glyph.curve(20.7, 18.4, 16.75, 22.02, 11.9, 22.02)
            glyph.curve(6.7, 22.02, 2.5, 17.9, 2.5, 12.73)
            glyph.curve(2.5, 8.7, 4.9, 5.15, 8.38, 3.93)
            return glyph.strokedPath(line).applying(CGAffineTransform(translationX: 0.2, y: -0.25))
        case "qq", "aloha-qq":
            glyph.move(15.94, 4.77)
            glyph.curve(15.41, 6.85, 13.86, 8.52, 11.77, 9.56)
            glyph.line(14.84, 14.74)
            glyph.curve(15.13, 15.23, 15.26, 15.74, 15.26, 16.32)
            glyph.curve(15.26, 18.12, 13.58, 19.5, 11.49, 19.5)
            glyph.curve(9.49, 19.5, 8.02, 18.21, 8.02, 16.42)
            glyph.curve(8.02, 14.62, 9.59, 13.24, 11.59, 13.24)
            glyph.curve(11.89, 13.24, 12.11, 13.3, 12.48, 13.38)
            glyph.line(8.77, 7.23)
            glyph.curve(8.41, 6.81, 8.58, 6.3, 9.21, 6.3)
            glyph.curve(11.93, 6.3, 14.06, 5.79, 15.64, 4.56)
            glyph.curve(15.78, 4.44, 15.99, 4.58, 15.94, 4.77)
            glyph.closeSubpath()
            glyph.addPath(ring)
        case "kugou":
            glyph.move(10, 10.73)
            glyph.line(13.45, 7.27)
            glyph.line(15.94, 7.27)
            glyph.line(11.72, 11.59)
            glyph.line(15.29, 15.99)
            glyph.line(15.19, 16.13)
            glyph.line(12.91, 16.13)
            glyph.line(9.89, 12.46)
            glyph.line(9.46, 16.13)
            glyph.line(7.4, 16.13)
            glyph.line(8.27, 7.27)
            glyph.line(10.43, 7.27)
            glyph.closeSubpath()
            glyph.addPath(ring)
        case "qishui":
            glyph.move(18.91, 2.66)
            glyph.line(20.14, 7.11)
            glyph.line(15.97, 7.11)
            glyph.line(17.9, 14.34)
            glyph.line(21.3, 14.34)
            glyph.line(13.78, 16.82)
            glyph.line(17.86, 16.82)
            glyph.curve(17.4, 19.45, 14.95, 21.34, 11.95, 21.34)
            glyph.curve(8.78, 21.34, 6.04, 18.82, 6.04, 15.94)
            glyph.line(2.7, 15.94)
            glyph.line(10.56, 13.46)
            glyph.line(6.3, 13.46)
            glyph.curve(7.2, 11.06, 9.44, 9.52, 11.88, 9.52)
            glyph.line(10.06, 2.66)
            glyph.closeSubpath()
        case "bodian":
            glyph.move(10.42, 5.19)
            glyph.line(10.42, 9.05)
            glyph.line(15.1, 10.18)
            glyph.curve(17.3, 10.8, 18.56, 12.3, 18.56, 14.32)
            glyph.line(18.56, 17.9)
            glyph.curve(18.56, 20.5, 16.5, 22.1, 13.7, 21.7)
            glyph.line(8.06, 20.46)
            glyph.curve(6.4, 19.98, 5.44, 18.44, 5.44, 16.48)
            glyph.line(5.44, 5.19)
            glyph.curve(5.44, 3.3, 6.35, 2.2, 7.9, 2.2)
            glyph.curve(9.35, 2.2, 10.42, 3.45, 10.42, 5.19)
            glyph.closeSubpath()
            glyph = glyph.strokedPath(line)
            glyph.move(10.3, 12.75)
            glyph.line(14.75, 15.05)
            glyph.curve(15.2, 15.3, 15.15, 15.85, 14.7, 16)
            glyph.line(10.3, 17.6)
            glyph.curve(9.9, 17.75, 9.5, 17.5, 9.5, 17.05)
            glyph.line(9.5, 13.25)
            glyph.curve(9.5, 12.75, 9.9, 12.5, 10.3, 12.75)
            glyph.closeSubpath()
        case "youtube":
            // The YouTube play mark in the same single-color line
            // style as the marks above: a rounded-rectangle screen
            // (wider than tall, as the real mark is) with the play
            // triangle filled in its center.
            glyph.addRoundedRect(in: CGRect(x: 1.9, y: 4.9, width: 20.2, height: 14.2),
                                 cornerSize: CGSize(width: 4.2, height: 4.2))
            glyph = glyph.strokedPath(line)
            glyph.move(10.1, 8.7)
            glyph.line(10.1, 15.3)
            glyph.line(15.9, 12)
            glyph.closeSubpath()
        default: break
        }
        return glyph
    }

    private static let ring = Path(ellipseIn: CGRect(x: 2.4, y: 2.4, width: 19.2, height: 19.2))
        .strokedPath(StrokeStyle(lineWidth: 1.8))
}

private extension Path {
    mutating func move(_ x: CGFloat, _ y: CGFloat) { move(to: CGPoint(x: x, y: y)) }
    mutating func line(_ x: CGFloat, _ y: CGFloat) { addLine(to: CGPoint(x: x, y: y)) }
    mutating func curve(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ x: CGFloat, _ y: CGFloat) {
        addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: x1, y: y1), control2: CGPoint(x: x2, y: y2))
    }
}

/// The platform's mark in the surrounding foreground color.
struct AlohaPlatformMark: View {
    let provider: String
    var glyph: String? = nil
    var shortName: String = ""
    var name: String = ""
    var size: CGFloat = 20

    var body: some View {
        AlohaPlatformGlyph(provider: provider, glyph: glyph, shortName: shortName)
            .frame(width: size, height: size)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name.isEmpty ? provider : name)
    }
}

