import CoreText
import UIKit

/// One mote's place in a digit, a tick, a symbol or an emoji. Mirrors `GlyphPoint` in
/// OnboardingLight.metal.
nonisolated struct LightGlyphPoint: Sendable {
    /// Fractions of the glyph's square from its centre, y up.
    var x: Float
    var y: Float
    /// Its colour, then how near it is to an edge in the picture.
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
            switch kind {
            case .tick: return drawTick(in: context, side: CGFloat(side))
            case .symbol: return drawSymbol(in: context, side: CGFloat(side))
            case .digit, .emoji: break
            }
            let line = CTLineCreateWithAttributedString(NSAttributedString(
                string: text, attributes: [.font: font, .foregroundColor: UIColor.white]))
            let ink = CTLineGetImageBounds(line, context)
            context.textPosition = CGPoint(x: CGFloat(side) / 2 - ink.midX, y: CGFloat(side) / 2 - ink.midY)
            CTLineDraw(line, context)
        }

        let inked = (0..<side * side).filter { pixels[$0 * 4 + 3] > 110 }
        guard !inked.isEmpty else { return [LightGlyphPoint](repeating: .init(x: 0, y: 0, color: .zero), count: count) }

        // How sharply the ink or its colour changes a few pixels to either side.
        func edge(at pixel: Int) -> UInt8 {
            let (x, y, reach) = (pixel % side, pixel / side, 4)
            guard x >= reach, y >= reach, x < side - reach, y < side - reach else { return 255 }
            var sharpest = 0
            for other in [pixel - reach, pixel + reach, pixel - reach * side, pixel + reach * side] {
                if pixels[other * 4 + 3] <= 110 { return 255 }
                let change = (0..<3).reduce(0) { $0 + abs(Int(pixels[pixel * 4 + $1]) - Int(pixels[other * 4 + $1])) }
                sharpest = max(sharpest, change)
            }
            return UInt8(min(sharpest * 2, 255))
        }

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
                pixels[pixel * 4], pixels[pixel * 4 + 1], pixels[pixel * 4 + 2], edge(at: pixel)))
        }
    }

    /// In green, which is how the shader knows it from a digit.
    private nonisolated func drawTick(in context: CGContext, side: CGFloat) {
        context.setStrokeColor(red: 0, green: 1, blue: 0, alpha: 1)
        context.setLineWidth(side * 0.10)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.addLines(between: [CGPoint(x: 0.24, y: 0.49), CGPoint(x: 0.42, y: 0.31), CGPoint(x: 0.76, y: 0.69)]
            .map { CGPoint(x: $0.x * side, y: $0.y * side) })
        context.strokePath()
    }

    /// In white, so that the shader lights it as it does a digit.
    private nonisolated func drawSymbol(in context: CGContext, side: CGFloat) {
        guard let image = UIImage(systemName: text, withConfiguration: UIImage.SymbolConfiguration(pointSize: side * 0.8))?
            .withTintColor(.white, renderingMode: .alwaysOriginal) else { return }
        // UIKit draws from the top down.
        context.translateBy(x: 0, y: side)
        context.scaleBy(x: 1, y: -1)
        let scale = side * 0.92 / max(image.size.width, image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        UIGraphicsPushContext(context)
        image.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
        UIGraphicsPopContext()
    }

    private nonisolated var font: UIFont {
        guard kind != .emoji else { return .systemFont(ofSize: 200) }
        let digits = UIFont.systemFont(ofSize: 250, weight: .semibold)
        return digits.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: 250) } ?? digits
    }
}
