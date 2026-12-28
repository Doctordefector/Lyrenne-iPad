import Foundation

/// Turns raw peaks into something worth looking at. Modern masters sit near full scale all the
/// time, so a peak on its own is a flat line; this measures it against the song's own recent
/// average and how much it usually swings. Rises quickly and falls slowly, so it swells instead
/// of flickering. One [step] per 33 ms. Twin of desktop's and Android's `LevelFollower`.
public struct LevelFollower: Sendable {
    private var average: Float = -1
    private var swing: Float = 0.05
    private var out: Float = 0

    public init() {}

    public mutating func step(_ peak: Float) -> Float {
        let p = min(max(peak, 0), 1)
        var target: Float = 0
        if p >= 0.002 {
            if average < 0 { average = p }
            average += 0.02 * (p - average)
            swing += 0.02 * (abs(p - average) - swing)
            target = min(max(0.5 + (p - average) / (4 * max(swing, average * 0.04)), 0), 1)
        }
        out += (target > out ? 0.45 : 0.10) * (target - out)
        return out
    }
}

/// How strongly a song plays, moment by moment, 0 to 1. Worked out once from its file, so while
/// it plays the glow only looks a number up: nothing listens to the audio.
public struct LoudnessCurve: Sendable, Equatable {
    /// 30 steps a second
    public static let stepsPerSecond = 30.0
    private var levels: [Float] = []

    public func level(at seconds: TimeInterval) -> Double? {
        let i = Int(seconds * Self.stepsPerSecond)
        return seconds >= 0 && levels.indices.contains(i) ? Double(levels[i]) : nil
    }

    /// Fed a song's samples in order, in pieces of any size, it builds the curve. Looks at one
    /// frame in four of the first channel.
    public struct Builder: Sendable {
        private let block: Int
        private let channels: Int
        private var follower = LevelFollower()
        private var curve = LoudnessCurve()
        private var peak: Int32 = 0
        private var frame = 0

        public init(sampleRate: Double, channels: Int) {
            block = max(Int(sampleRate / LoudnessCurve.stepsPerSecond), 1)
            self.channels = max(channels, 1)
        }

        /// 16-bit samples, channels interleaved
        public mutating func add(_ samples: UnsafeBufferPointer<Int16>) {
            let frames = samples.count / channels
            var i = 0
            while i < frames {
                peak = max(peak, abs(Int32(samples[i * channels])))
                // Never past the end of a step, so steps stay exactly in time
                let step = min(4, block - frame, frames - i)
                i += step
                frame += step
                if frame == block {
                    curve.levels.append(follower.step(Float(peak) / 32768))
                    peak = 0
                    frame = 0
                }
            }
        }

        public func finish() -> LoudnessCurve { curve }
    }
}
