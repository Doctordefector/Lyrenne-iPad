// The app runs on iPad and iPhone only. Anywhere else (swift test on a Mac or on Linux) this file
// is empty, so the package still builds there and the core tests can run.
#if canImport(UIKit)
import AVFoundation
import SwiftUI
import LyrenneCore

/// What everything that moves with the music moves by: one clock, so the glow, the player's
/// backdrop and the little bars swell together. Stepped by whoever draws, so with nothing on
/// screen nothing runs.
@MainActor @Observable
final class Glow {
    /// Low Power Mode holds the glow still
    private(set) var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    /// The window's size: every pane draws its own part of one glow
    var page: CGSize = .zero
    /// The player or the lyrics hide the pages
    var covered = false
    @ObservationIgnored weak var player: Player?
    @ObservationIgnored private var time = 0.0
    @ObservationIgnored private var energy = 0.35
    @ObservationIgnored private var last: Date?

    init() {
        NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled }
        }
    }

    /// Seconds of drift, faster through loud passages, and how strongly the music plays, 0 to 1
    func sample(_ date: Date) -> (time: Double, energy: Double) {
        let dt = min(max(date.timeIntervalSince(last ?? date), 0), 0.2)
        last = max(last ?? date, date)
        if dt > 0 {
            // Loudness not worked out yet: one slow breath every eight seconds
            let target = player?.level ?? 0.5 + 0.3 * sin(time * 0.8)
            energy += (target - energy) * min(dt * 9, 1)
            time += dt * (0.7 + 0.9 * energy)
        }
        return (time, energy)
    }
}

/// The cover's colours glowing behind the whole app, and in every pane of glass over it. Each
/// place that uses this draws its own part of the same glow over the solid page colour, then
/// [tint] on top. So the card and the tab bar look like frosted glass while a list scrolling
/// under them never shows through, and nothing is ever blurred. 15 frames a second at most, and
/// none while paused, hidden, in Low Power Mode or under Reduce Motion.
struct GlowBackground: View {
    var tint: Color = .clear
    /// Light caught on the top edge, for what floats
    var sheen = false
    @Environment(Glow.self) private var glow
    @Environment(Player.self) private var player
    @Environment(Palettes.self) private var palettes
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    /// How much of the cover's colour reaches the page at the loudest moment. A tint in the room,
    /// not a light show: 0.74 was tried and was too much. Android's GlowContrastTest holds the
    /// same number to 4.5:1 for text.
    private static let strength = 0.40

    var body: some View {
        let palette = palettes.palette(for: player.current?.thumbnail)
        let still = !player.isPlaying || reduceMotion || glow.lowPower || glow.covered || scenePhase != .active
        let window = glow.page
        ZStack {
            Color.lyBackground
            GeometryReader { g in
                let at = g.frame(in: .global)
                TimelineView(.animation(minimumInterval: 1.0 / 15, paused: still)) { context in
                    let now = glow.sample(context.date)
                    Canvas { gc, size in
                        gc.translateBy(x: -at.minX, y: -at.minY)
                        Self.lights(&gc, page: window == .zero ? size : window, palette, time: now.time, energy: now.energy)
                    }
                }
            }
            .id(palette)
            .transition(.opacity)
            tint
            if sheen {
                LinearGradient(stops: [.init(color: .white.opacity(0.025), location: 0), .init(color: .clear, location: 0.6)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
        .animation(LyrenneTokens.tintFade, value: palette)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Three slow overlapping lights, the same paths as desktop's and Android's
    private static func lights(_ gc: inout GraphicsContext, page: CGSize, _ palette: ArtPalette, time: Double, energy: Double) {
        let alpha: Double = strength * (0.80 + 0.20 * energy)
        let reach = Double(max(page.width, page.height))
        for (i, l) in all.enumerated() {
            let fx: Double = l.x + l.dx * sin(time * l.sx + l.phase)
            let fy: Double = l.y + l.dy * cos(time * l.sy + l.phase)
            let center = CGPoint(x: Double(page.width) * fx, y: Double(page.height) * fy)
            let radius = CGFloat(reach * l.r * (0.97 + 0.05 * energy))
            let color = palette.blob(i)
            let gradient = Gradient(stops: [.init(color: color.opacity(alpha), location: 0),
                                            .init(color: color.opacity(alpha * 0.45), location: 0.5),
                                            .init(color: color.opacity(0), location: 1)])
            gc.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                    with: .radialGradient(gradient, center: center, startRadius: 0, endRadius: radius))
        }
    }

    private struct Light: Sendable { let x, y, dx, dy, sx, sy, phase, r: Double }

    private static let all = [
        Light(x: 0.22, y: 0.06, dx: 0.16, dy: 0.12, sx: 0.062, sy: 0.051, phase: 0, r: 0.50),
        Light(x: 0.86, y: 0.36, dx: 0.12, dy: 0.22, sx: 0.047, sy: 0.068, phase: 2.1, r: 0.54),
        Light(x: 0.42, y: 0.98, dx: 0.26, dy: 0.10, sx: 0.055, sy: 0.041, phase: 4.0, r: 0.44),
    ]
}

extension Color {
    /// Cards, pills and tiles that sit still on the page: thin enough for the glow to come through
    static let lyGlass = Color.lyContainer.opacity(0.45)
    static let lyGlassHigh = Color.lyContainerHigh.opacity(0.45)
}

extension View {
    /// The page's own background, edge to edge
    func glowPage() -> some View { background { GlowBackground().ignoresSafeArea() } }
}

/// Clips the player sheet to its corners while it is dragged. It reaches out over the status bar
/// and the home indicator, which lie outside the view itself.
struct SheetShape: Shape {
    let radius: CGFloat
    let insets: EdgeInsets

    func path(in rect: CGRect) -> Path {
        let whole = CGRect(x: rect.minX - insets.leading, y: rect.minY - insets.top,
                           width: rect.width + insets.leading + insets.trailing, height: rect.height + insets.top + insets.bottom)
        return Path(roundedRect: whole, cornerRadius: radius)
    }
}

/// Works a song's loudness out from its file, faster than real time and once
enum LoudnessReader {
    static func read(_ url: URL) async -> LoudnessCurve? {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
              let reader = try? AVAssetReader(asset: asset) else { return nil }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { return nil }
        reader.add(output)
        guard reader.startReading() else { return nil }
        var builder: LoudnessCurve.Builder?
        var samples: [Int16] = []
        while let buffer = output.copyNextSampleBuffer() {
            if Task.isCancelled { reader.cancelReading(); return nil }
            guard let data = CMSampleBufferGetDataBuffer(buffer), let format = CMSampleBufferGetFormatDescription(buffer),
                  let kind = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee else { continue }
            let bytes = CMBlockBufferGetDataLength(data)
            if samples.count != bytes / 2 { samples = [Int16](repeating: 0, count: bytes / 2) }
            let copied = samples.withUnsafeMutableBytes { raw in
                raw.baseAddress.map { CMBlockBufferCopyDataBytes(data, atOffset: 0, dataLength: raw.count, destination: $0) } ?? -1
            }
            guard copied == kCMBlockBufferNoErr else { continue }
            var b = builder ?? LoudnessCurve.Builder(sampleRate: kind.mSampleRate, channels: Int(kind.mChannelsPerFrame))
            samples.withUnsafeBufferPointer { b.add($0) }
            builder = b
        }
        return reader.status == .completed ? builder?.finish() : nil
    }
}

/// What to call the thing Lyrenne is running on
@MainActor let deviceName = UIDevice.current.userInterfaceIdiom == .phone ? "iPhone" : "iPad"
#endif
