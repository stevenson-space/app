import CoreText
import UIKit

/// One mote's place in a digit or an emoji. Mirrors `GlyphPoint` in
/// OnboardingLight.metal.
nonisolated struct LightGlyphPoint: Sendable {
    /// Fractions of the glyph's square from its centre, y up.
    var x: Float
    var y: Float
    var color: SIMD4<UInt8>
}

extension LightForm.Glyph {
    private nonisolated static let side = 256

    /// Draws the glyph and scatters `count` points over its inked parts.
    @concurrent nonisolated func points(count: Int) async -> [LightGlyphPoint] {
        let side = Self.side
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            let line = CTLineCreateWithAttributedString(NSAttributedString(
                string: text, attributes: [.font: font, .foregroundColor: UIColor.white]))
            let ink = CTLineGetImageBounds(line, context)
            context.textPosition = CGPoint(x: CGFloat(side) / 2 - ink.midX, y: CGFloat(side) / 2 - ink.midY)
            CTLineDraw(line, context)
        }

        let inked = (0..<side * side).filter { pixels[$0 * 4 + 3] > 110 }
        guard !inked.isEmpty else { return [LightGlyphPoint](repeating: .init(x: 0, y: 0, color: .zero), count: count) }

        // Seeded, so a glyph always has the same grain.
        var state: UInt64 = 7
        func random() -> Float {
            state = state * 16807 % 2_147_483_647
            return Float(state) / 2_147_483_648
        }
        return (0..<count).map { _ in
            let pixel = inked[min(Int(random() * Float(inked.count)), inked.count - 1)]
            let x = (Float(pixel % side) + random()) / Float(side) - 0.5
            // The first row of a bitmap context is the top of the picture.
            let y = 0.5 - (Float(pixel / side) + random()) / Float(side)
            return LightGlyphPoint(x: x, y: y, color: SIMD4(
                pixels[pixel * 4], pixels[pixel * 4 + 1], pixels[pixel * 4 + 2], 255))
        }
    }

    private nonisolated var font: UIFont {
        guard !isEmoji else { return .systemFont(ofSize: 200) }
        let digits = UIFont.systemFont(ofSize: 250, weight: .semibold)
        return digits.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: 250) } ?? digits
    }
}
