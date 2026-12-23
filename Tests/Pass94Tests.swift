import SwiftUI
import XCTest
@testable import PodSkipper

/// Pass 94, C6: the text on a show's header is white, and white is readable on every colour a cover can give the header.
@MainActor
final class Pass94Tests: XCTestCase {
    func testWhiteReadsOnEveryHeaderColour() {
        var lowest = (ratio: Double.infinity, name: "")
        for hue in stride(from: 0.0, to: 1.0, by: 1.0 / 72) {
            for saturation in [0.0, 0.2, 0.5, 1.0] {
                for brightness in [0.0, 0.35, 0.6, 1.0] {
                    let ground = UIColor(ArtworkPalette(hue: hue, saturation: saturation, brightness: brightness).headerFlat)
                    // The summary's white is 90 %; the links and counts are full white.
                    let ratio = contrast(ground, whiteAt: 0.9)
                    if ratio < lowest.ratio { lowest = (ratio, "hue \(hue) saturation \(saturation) brightness \(brightness)") }
                }
            }
        }
        XCTAssertGreaterThanOrEqual(lowest.ratio, 4.5, lowest.name)
    }

    private func contrast(_ ground: UIColor, whiteAt opacity: Double) -> Double {
        var (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        ground.getRed(&r, green: &g, blue: &b, alpha: &a)
        func luminance(_ parts: [Double]) -> Double {
            let l = parts.map { $0 <= 0.03928 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            return 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2]
        }
        let under = [Double(r), Double(g), Double(b)]
        let text = under.map { opacity + (1 - opacity) * $0 }
        return (luminance(text) + 0.05) / (luminance(under) + 0.05)
    }
}
