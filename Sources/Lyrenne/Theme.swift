// The app runs on iPad and iPhone only. Anywhere else (swift test on a Mac or on Linux) this file
// is empty, so the package still builds there and the core tests can run.
#if canImport(UIKit)
import CoreText
import SwiftUI
import UIKit

// The Lyrenne look: docs/LYRENNE_LOOK.md is the source of truth for every value here.

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    // Base palette, dark
    static let lyBackground = Color(hex: 0x121110)
    static let lySurface = Color(hex: 0x181715)
    static let lyContainerLow = Color(hex: 0x161513)
    static let lyContainer = Color(hex: 0x1D1B19)
    static let lyContainerHigh = Color(hex: 0x2A2622)
    static let lyContainerHighest = Color(hex: 0x332E29)
    static let lyOnSurface = Color(hex: 0xECE8E2)
    static let lyOnSurfaceVariant = Color(hex: 0xC7C0B6)
    /// Fills only, never text
    static let bronze = Color(hex: 0xA37C43)
    /// The accent: text, icons, the Play button fill, progress
    static let gold = Color(hex: 0xE3C089)
    static let onGold = Color(hex: 0x2A1B06)
    static let lyPrimaryContainer = Color(hex: 0x4A3819)
    static let lyOutlineVariant = Color(hex: 0x3A3530)
    static let lyError = Color(hex: 0xF2B8B5)
}

enum LyrenneTokens {
    // Radii
    static let radiusSmall: CGFloat = 6   // small art in rows
    static let radiusTile: CGFloat = 12   // tiles, cards, large art
    static let radiusSheet: CGFloat = 20  // mini player dock, sheets, lyrics card
    static let radiusField: CGFloat = 28  // search field
    // Spacing, on a 4 point grid
    static let gutter: CGFloat = 20
    static let shelfGap: CGFloat = 14
    static let sectionGap: CGFloat = 28
    static let rowHeight: CGFloat = 60
    static let rowArt: CGFloat = 48
    static let tileWidth: CGFloat = 156
    static let touch: CGFloat = 48
    // Icons
    static let icon: CGFloat = 24
    static let iconMini: CGFloat = 28
    static let iconTransport: CGFloat = 32
    static let iconPlay: CGFloat = 36
    // Shell
    static let railWidth: CGFloat = 72
    static let barHeight: CGFloat = 64
    static let dockHeight: CGFloat = 64
    /// Colour changes between songs
    static let tintFade = Animation.easeInOut(duration: 0.6)
}

/// Plus Jakarta Sans, bundled (Resources/Fonts) and registered on first use. A variable font, so
/// each weight is the wght axis set on one face rather than a separate file.
enum LyrenneFont {
    private struct Names: Sendable { var regular: String?; var italic: String? }
    private static let names = register()

    /// The fonts sit in the target's resource bundle, which xtool copies next to the executable.
    /// Looked up by hand: SwiftPM's Bundle.module stops the app when the bundle is not where it expects.
    private static func register() -> Names {
        let bundles = [Bundle.main] + ((try? FileManager.default.contentsOfDirectory(at: Bundle.main.bundleURL, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "bundle" }.compactMap(Bundle.init(url:))
        func load(_ file: String) -> String? {
            for bundle in bundles {
                guard let url = bundle.url(forResource: file, withExtension: "ttf", subdirectory: "Fonts")
                        ?? bundle.url(forResource: file, withExtension: "ttf") else { continue }
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil) // already registered is fine
                let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor]
                return descriptors?.first.flatMap { CTFontDescriptorCopyAttribute($0, kCTFontNameAttribute) as? String }
            }
            return nil
        }
        return Names(regular: load("PlusJakartaSans-Variable"), italic: load("PlusJakartaSans-Italic-Variable"))
    }

    /// The face at [weight] (200 to 800); the system font at that weight if the font didn't load
    static func uiFont(_ size: CGFloat, _ weight: CGFloat, italic: Bool = false) -> UIFont {
        guard let name = italic ? names.italic ?? names.regular : names.regular else {
            return .systemFont(ofSize: size, weight: systemWeight(weight))
        }
        let wght = 0x77676874 // 'wght'
        let descriptor = UIFontDescriptor(fontAttributes: [
            .name: name,
            UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): [wght: weight],
        ])
        return UIFont(descriptor: descriptor, size: size)
    }

    static func font(_ size: CGFloat, _ weight: CGFloat, italic: Bool = false) -> Font {
        Font(uiFont(size, weight, italic: italic))
    }

    private static func systemWeight(_ w: CGFloat) -> UIFont.Weight {
        switch w {
        case ..<350: .light
        case ..<450: .regular
        case ..<550: .medium
        case ..<650: .semibold
        case ..<750: .bold
        default: .heavy
        }
    }
}

/// The type scale
enum LyrenneType {
    case display, headline, playerTitle, section, titleM, body, secondary, label
    case lyricsPhone, lyricsTablet, lyricsCard

    var size: CGFloat {
        switch self {
        case .display: 34
        case .headline: 28
        case .playerTitle: 24
        case .section: 20
        case .titleM: 16
        case .body: 15
        case .secondary: 14
        case .label: 12
        case .lyricsPhone: 28
        case .lyricsTablet: 36
        case .lyricsCard: 20
        }
    }

    var lineHeight: CGFloat {
        switch self {
        case .display: 40
        case .headline: 34
        case .playerTitle: 30
        case .section: 26
        case .titleM: 22
        case .body: 22
        case .secondary: 20
        case .label: 16
        case .lyricsPhone: 35
        case .lyricsTablet: 45
        case .lyricsCard: 26
        }
    }

    var weight: CGFloat {
        switch self {
        case .display, .headline, .lyricsPhone, .lyricsTablet, .lyricsCard: 800
        case .playerTitle, .section: 700
        case .titleM, .label: 600
        case .body: 400
        case .secondary: 500
        }
    }

    var tracking: CGFloat {
        switch self {
        case .display: -0.5
        case .headline, .lyricsTablet: -0.4
        case .playerTitle, .lyricsPhone: -0.3
        case .section, .lyricsCard: -0.2
        case .titleM, .body, .secondary: 0
        case .label: 0.2
        }
    }

    var font: Font { LyrenneFont.font(size, weight) }
    var uiFont: UIFont { LyrenneFont.uiFont(size, weight) }
}

extension View {
    /// Font, tracking and line height of a role in the type scale
    func lyrenneType(_ type: LyrenneType) -> some View {
        font(type.font)
            .tracking(type.tracking)
            .lineSpacing(max(0, type.lineHeight - type.uiFont.lineHeight))
    }

    /// The one shadow large art casts: blur 24, 12 down, black at 35%
    func artShadow() -> some View {
        shadow(color: .black.opacity(0.35), radius: 12, y: 12)
    }
}

/// Lyrenne's buttons: capsules, flat, the brand doing the work instead of system grey.
/// - primary: gold, a soft gold-to-bronze wash top to bottom, dark text. One per screen
/// - secondary: a dark capsule with a thin gold hairline, light text, gold icon
/// Both shrink a touch while pressed and fade when disabled. [compact] is the 36 point size for
/// rows of small actions (lyrics timing, error retries).
struct LyrenneButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary }
    var kind: Kind
    var compact = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(GoldIconLabel(goldIcon: kind == .secondary))
            .lyrenneType(compact ? .label : .titleM)
            .foregroundStyle(kind == .primary ? Color.onGold : Color.lyOnSurface)
            .padding(.horizontal, compact ? 14 : 22)
            .frame(minHeight: compact ? 36 : 48)
            .background {
                if kind == .primary {
                    Capsule().fill(LinearGradient(colors: [Color.gold, Color(hex: 0xD2A867)], startPoint: .top, endPoint: .bottom))
                } else {
                    Capsule().fill(Color.lyGlassHigh)
                        .overlay(Capsule().strokeBorder(Color.gold.opacity(0.32), lineWidth: 1))
                }
            }
            .contentShape(.capsule)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .brightness(configuration.isPressed ? -0.04 : 0)
            .opacity(enabled ? 1 : 0.45)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }
}

/// Icon and title side by side, the icon gold on secondary buttons
private struct GoldIconLabel: LabelStyle {
    let goldIcon: Bool
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon.foregroundStyle(goldIcon ? Color.gold : Color.onGold)
            configuration.title
        }
    }
}

extension ButtonStyle where Self == LyrenneButtonStyle {
    static var lyPrimary: LyrenneButtonStyle { LyrenneButtonStyle(kind: .primary) }
    static var lySecondary: LyrenneButtonStyle { LyrenneButtonStyle(kind: .secondary) }
    static var lySecondaryCompact: LyrenneButtonStyle { LyrenneButtonStyle(kind: .secondary, compact: true) }
}

/// Two to four choices side by side, in place of the system's grey segmented picker: an outlined
/// capsule track, the picked choice a gold capsule that slides to the one tapped.
struct Segmented<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value
    @Namespace private var thumb

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { value, title in
                let on = value == selection
                Button { withAnimation(.snappy(duration: 0.28)) { selection = value } } label: {
                    Text(title).lyrenneType(.label).lineLimit(1).minimumScaleFactor(0.8)
                        .foregroundStyle(on ? Color.onGold : Color.lyOnSurfaceVariant)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background {
                            if on { Capsule().fill(Color.gold).matchedGeometryEffect(id: "thumb", in: thumb) }
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Color.lyGlass, in: .capsule)
        .overlay(Capsule().strokeBorder(Color.lyOutlineVariant, lineWidth: 1))
    }
}

/// A rounded pill: mood chips, filters, recent searches, Library's sections
struct Pill: View {
    let title: String
    var icon: String?
    var selected = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).font(.system(size: 13, weight: .semibold)) }
                Text(title).lyrenneType(.label).lineLimit(1)
            }
            .padding(.horizontal, 16)
            .frame(height: 36)
            .foregroundStyle(selected ? Color.gold : Color.lyOnSurface)
            .background(selected ? Color.lyPrimaryContainer : Color.lyGlass, in: .capsule)
            .padding(.vertical, 6) // a 48 point target around a 36 point pill
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The gold round Play button: 72 in the player, 56 on collections and full-screen lyrics
struct PlayButton: View {
    let playing: Bool
    var size: CGFloat = 72
    var loading = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(Color.gold)
                if loading {
                    ProgressView().tint(Color.onGold)
                } else {
                    Image(systemName: playing ? "pause.fill" : "play.fill")
                        .font(.system(size: size >= 72 ? LyrenneTokens.iconPlay : size * 0.46, weight: .semibold))
                        .foregroundStyle(Color.onGold)
                        .offset(x: playing ? 0 : size * 0.03) // the triangle's weight sits left of its box
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .frame(width: size, height: size)
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(playing ? "Pause" : "Play")
    }
}

/// A section's title, with "More" in gold when there is somewhere to go
struct SectionTitle<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).lyrenneType(.section).foregroundStyle(Color.lyOnSurface).lineLimit(1)
            Spacer(minLength: 12)
            trailing
        }
        .padding(.horizontal, LyrenneTokens.gutter)
    }
}

extension SectionTitle where Trailing == EmptyView {
    init(_ title: String) { self.title = title; self.trailing = EmptyView() }
}

/// A slow light sweep over loading placeholders; still under Reduce Motion
struct Shimmer: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = -1

    func body(content: Content) -> some View {
        content
            .overlay {
                if !reduceMotion {
                    GeometryReader { g in
                        LinearGradient(colors: [.clear, Color.white.opacity(0.06), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: g.size.width * 0.6)
                            .offset(x: phase * g.size.width * 1.6)
                    }
                    .allowsHitTesting(false)
                }
            }
            .clipped()
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: 1.8).repeatForever(autoreverses: false)) { phase = 1 }
            }
    }
}

extension View {
    func shimmer() -> some View { modifier(Shimmer()) }
}
#endif
