import XCTest
@testable import LyrenneCore

/// The curve the glow follows while a song plays
final class LoudnessTests: XCTestCase {
    /// Ten seconds at 44.1 kHz stereo, a loud tenth of a second every half second, in odd-sized pieces
    private func curve(gain: Float = 1) -> LoudnessCurve {
        let rate = 44_100
        var samples: [Int16] = []
        for i in 0..<rate * 10 {
            let loud = i % (rate / 2) < rate / 10
            let v = Int16((loud ? 0.95 : 0.7) * gain * 32_000)
            samples += [v, 0]
        }
        var builder = LoudnessCurve.Builder(sampleRate: Double(rate), channels: 2)
        samples.withUnsafeBufferPointer { all in
            var at = 0
            while at < all.count {
                let n = min(2 * 1023, all.count - at)
                builder.add(UnsafeBufferPointer(rebasing: all[at..<at + n]))
                at += n
            }
        }
        return builder.finish()
    }

    func testSwellsWithTheBeat() {
        let c = curve()
        let late = stride(from: 5.0, to: 9.9, by: 0.033).compactMap { c.level(at: $0) }
        XCTAssertTrue(late.max()! - late.min()! > 0.3)
        XCTAssertTrue(late.allSatisfy { (0...1).contains($0) })
        // On the beat it is higher than just before the next one
        XCTAssertTrue(c.level(at: 7.1)! > c.level(at: 7.45)!)
    }

    func testAQuietSongLooksLikeALoudOne() { // once it has heard a few seconds
        let loud = curve(), quiet = curve(gain: 0.2)
        for t in stride(from: 6.0, to: 9.5, by: 0.1) { XCTAssertTrue(abs(loud.level(at: t)! - quiet.level(at: t)!) < 0.03) }
    }

    func testKnowsWhereTheSongEnds() {
        let c = curve()
        XCTAssertTrue(c.level(at: 9.9) != nil)
        XCTAssertTrue(c.level(at: 10.5) == nil)
        XCTAssertTrue(c.level(at: -1) == nil)
        XCTAssertTrue(LoudnessCurve().level(at: 0) == nil)
    }

    func testSilenceSettlesToNothing() {
        var f = LevelFollower()
        for _ in 0..<100 { _ = f.step(0.8) }
        for _ in 0..<200 { _ = f.step(0) }
        XCTAssertTrue(f.step(0) < 0.01)
    }
}
