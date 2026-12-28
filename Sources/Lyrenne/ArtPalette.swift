// The app runs on iPad and iPhone only. Anywhere else (swift test on a Mac or on Linux) this file
// is empty, so the package still builds there and the core tests can run.
#if canImport(UIKit)
import ImageIO
import SwiftUI
import LyrenneCore

/// A cover's hues, shown at the saturation and brightness Lyrenne picks for each surface, so text
/// on them always reads (docs/LYRENNE_LOOK.md, "Art tint"). ArtTint in the core finds the hues.
struct ArtPalette: Hashable, Sendable {
    var hues: [Double]

    static let bronze = ArtPalette(hues: [ArtTint.bronzeHue])

    func hue(_ i: Int) -> Double { hues.isEmpty ? ArtTint.bronzeHue : hues[i % hues.count] }

    private func color(_ hue: Double, _ s: Double, _ v: Double) -> Color {
        Color(hue: hue / 360, saturation: s, brightness: v)
    }

    var dock: Color { color(hue(0), 0.45, 0.22) }
    var lyricsCard: Color { color(hue(0), 0.40, 0.30) }
    var header: Color { color(hue(0), 0.50, 0.34) }
    /// The backdrop's three blobs: saturation 0.75 to 0.45, value never above 0.36
    func blob(_ i: Int) -> Color {
        let s = [0.75, 0.60, 0.45], v = [0.36, 0.30, 0.26]
        return color(hue(i), s[i % 3], v[i % 3])
    }
}

/// Palettes worked out so far, by cover URL. Covers are fetched again through URLSession (whose
/// cache already holds what AsyncImage showed) and read off the main thread.
@MainActor @Observable
final class Palettes {
    private var known: [URL: ArtPalette] = [:]
    @ObservationIgnored private var asked: Set<URL> = []

    func palette(for url: URL?) -> ArtPalette {
        url.flatMap { known[$0] } ?? .bronze
    }

    func load(_ url: URL?) async {
        guard let url, known[url] == nil, !asked.contains(url) else { return }
        asked.insert(url)
        guard let (data, _) = try? await URLSession.shared.data(from: url) else { asked.remove(url); return }
        let hues = await Task.detached(priority: .utility) { CoverPixels.hues(data) }.value
        known[url] = hues.map(ArtPalette.init(hues:)) ?? .bronze
    }
}

enum CoverPixels {
    /// The cover downscaled to 64x64, then its hues
    static func hues(_ data: Data) -> [Double]? {
        let side = 64
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceThumbnailMaxPixelSize: side] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return drawn ? ArtTint.hues(rgba: pixels) : nil
    }
}

/// Three soft blobs of the cover's hues drifting slowly behind the player (one loop about 40 s) and
/// swelling with the music, drawn at 30 fps at most. Still while the music is paused, in Low Power
/// Mode or when [visible] is false; a plain two-stop gradient under Reduce Motion. A new palette cross-fades in over 600 ms.
struct Backdrop: View {
    let palette: ArtPalette
    let playing: Bool
    var visible = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(Glow.self) private var glow

    var body: some View {
        ZStack {
            Color.lyBackground
            Group {
                if reduceMotion {
                    LinearGradient(colors: [palette.blob(0), palette.blob(1).opacity(0.6), Color.lyBackground],
                                   startPoint: .top, endPoint: .bottom)
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !playing || !visible || glow.lowPower || scenePhase != .active)) { context in
                        let now = glow.sample(context.date)
                        Canvas { gc, size in
                            let loop = 2 * Double.pi / 40
                            let reach = max(size.width, size.height) * CGFloat(0.92 + 0.14 * now.energy)
                            // Each blob circles its own home at its own pace
                            let homes: [(x: Double, y: Double, r: Double, speed: Double, phase: Double)] = [
                                (0.25, 0.18, 0.75, 1.0, 0), (0.85, 0.45, 0.65, 0.8, 2.1), (0.35, 0.85, 0.7, 1.2, 4.2),
                            ]
                            for (i, home) in homes.enumerated() {
                                let angle: Double = now.time * loop * home.speed + home.phase
                                let fx: Double = home.x + 0.12 * cos(angle)
                                let fy: Double = home.y + 0.08 * sin(angle * 1.3)
                                let center = CGPoint(x: size.width * CGFloat(fx), y: size.height * CGFloat(fy))
                                let radius: CGFloat = reach * CGFloat(home.r)
                                let color = palette.blob(i).opacity(0.78 + 0.22 * now.energy)
                                gc.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                                        with: .radialGradient(Gradient(colors: [color, color.opacity(0)]),
                                                              center: center, startRadius: 0, endRadius: radius))
                            }
                            // Kept subtle: the bottom stays calm under the controls and cards
                            gc.fill(Path(CGRect(origin: .zero, size: size)),
                                    with: .linearGradient(Gradient(stops: [.init(color: .clear, location: 0.55),
                                                                           .init(color: Color.lyBackground.opacity(0.65), location: 1)]),
                                                          startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                        }
                    }
                }
            }
            .id(palette)
            .transition(.opacity)
        }
        .animation(LyrenneTokens.tintFade, value: palette)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
#endif
