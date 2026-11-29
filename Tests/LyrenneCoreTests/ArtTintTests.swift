import XCTest
@testable import LyrenneCore

/// The room colour taken from a cover (docs/LYRENNE_LOOK.md, "Art tint")
final class ArtTintTests: XCTestCase {
    /// 64x64 RGBA pixels, [fill] deciding each pixel's colour from its index
    private func cover(_ fill: (Int) -> (UInt8, UInt8, UInt8)) -> [UInt8] {
        (0..<64 * 64).flatMap { i -> [UInt8] in let (r, g, b) = fill(i); return [r, g, b, 255] }
    }

    func testGreyscaleCoverFallsBackToBronze() {
        XCTAssertEqual(ArtTint.hues(rgba: cover { i in let v = UInt8(i % 256); return (v, v, v) }), [ArtTint.bronzeHue])
        XCTAssertEqual(ArtTint.hues(rgba: cover { _ in (0, 0, 0) }), [ArtTint.bronzeHue])
        XCTAssertEqual(ArtTint.hues(rgba: []), [ArtTint.bronzeHue])
    }

    func testOneColourGivesItsBin() {
        XCTAssertEqual(ArtTint.hues(rgba: cover { _ in (200, 40, 40) }), [15]) // red, bin 0
    }

    func testStrongestFirstAndNeighboursSkipped() {
        // Half saturated blue, a quarter orange, a quarter orange-yellow right next to it
        let hues = ArtTint.hues(rgba: cover { i in
            switch i % 4 {
            case 0, 1: (20, 40, 220)  // blue, 234 degrees: bin 7
            case 2: (230, 120, 20)    // orange, 29 degrees: bin 0
            default: (230, 150, 20)   // 37 degrees, bin 1: next to orange, so not taken
            }
        })
        XCTAssertEqual(hues, [225, 15])
    }

    func testNearGreysAreSkipped() {
        // A silver cover whose greys lean faintly blue, with a small gold patch: gold is the hue
        let hues = ArtTint.hues(rgba: cover { i in i % 8 == 0 ? (227, 192, 137) : (180, 186, 200) })
        XCTAssertEqual(hues, [45])
        // Dark pixels count for nothing, however saturated
        XCTAssertEqual(ArtTint.hues(rgba: cover { _ in (40, 0, 0) }), [ArtTint.bronzeHue])
    }

    func testSmallBinsAreIgnored() {
        // Green over a few red pixels: red holds under 4% of the weight
        let hues = ArtTint.hues(rgba: cover { i in i % 50 == 0 ? (220, 30, 30) : (30, 200, 60) })
        XCTAssertEqual(hues, [135])
    }

    func testHueWrapsAroundRed() {
        // Bins 0 and 11 are neighbours: magenta-red and orange-red are one colour family
        XCTAssertEqual(ArtTint.distance(0, 11), 1)
        XCTAssertEqual(ArtTint.distance(2, 9), 5)
    }

    func testHsvRoundTrip() {
        for (r, g, b) in [(1.0, 0.0, 0.0), (0.2, 0.6, 0.4), (0.9, 0.9, 0.1), (0.1, 0.2, 0.9), (0.5, 0.5, 0.5)] {
            let (h, s, v) = ArtTint.hsv(r: r, g: g, b: b)
            let back = ArtTint.rgb(h: h, s: s, v: v)
            XCTAssertEqual(back.r, r, accuracy: 0.001)
            XCTAssertEqual(back.g, g, accuracy: 0.001)
            XCTAssertEqual(back.b, b, accuracy: 0.001)
        }
    }

    /// The spec's promise: onSurface text on any tinted surface (value capped at 0.36) is 4.5:1 or more
    func testTextOnEveryTintIsLegible() {
        let onSurface = ArtTint.luminance(r: 0xEC / 255.0, g: 0xE8 / 255.0, b: 0xE2 / 255.0)
        for hue in stride(from: 0.0, to: 360, by: 5) {
            for (s, v) in [(0.45, 0.22), (0.75, 0.36), (0.45, 0.36), (0.40, 0.30), (0.50, 0.34)] {
                let c = ArtTint.rgb(h: hue, s: s, v: v)
                let ratio = ArtTint.contrast(onSurface, ArtTint.luminance(r: c.r, g: c.g, b: c.b))
                XCTAssertGreaterThanOrEqual(ratio, 4.5, "hue \(hue) s \(s) v \(v)")
            }
        }
    }
}

/// Word timing kept from Apple's TTML, for the karaoke fill
final class LyricWordsTests: XCTestCase {
    func testWordsAndBackgroundVocals() {
        let xml = #"<p begin="00:10.000" end="00:13.000"><span begin="00:10.000" end="00:10.500">Rock</span> "#
            + #"<span begin="00:10.500" end="00:11.000">&amp;</span> <span begin="00:11.000" end="00:11.400">ro</span>"#
            + #"<span begin="00:11.400" end="00:12.000">ll</span><span ttm:role="x-bg" begin="00:12.000" end="00:13.000">"#
            + #"<span begin="00:12.000" end="00:13.000">(back)</span></span></p>"#
        let lines = Lyrics.ttml(xml)
        XCTAssertEqual(lines.count, 1)
        XCTAssertEqual(lines[0].text, "Rock & roll (back)")
        let words = lines[0].words
        XCTAssertEqual(words.map(\.text), ["Rock", "&", "ro", "ll", "(back)"])
        XCTAssertEqual(words.map(\.spaceAfter), [true, true, false, false, false])
        XCTAssertEqual(words.map(\.background), [false, false, false, false, true])
        XCTAssertEqual(words[2].time, 11, accuracy: 0.001)
        XCTAssertEqual(words[3].end, 12, accuracy: 0.001)
    }

    func testLineTimingOnlyHasNoWords() {
        XCTAssertEqual(Lyrics.ttml(#"<p begin="5.0" end="6">Hello there</p>"#), [LyricLine(time: 5, text: "Hello there")])
        XCTAssertTrue(Lyrics.parse("[00:01.00] plain lrc").allSatisfy(\.words.isEmpty))
    }
}
