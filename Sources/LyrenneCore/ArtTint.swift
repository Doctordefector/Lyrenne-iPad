import Foundation

/// The "room colour" of docs/LYRENNE_LOOK.md: up to three hues taken from a cover, which the app
/// then shows at its own saturation and brightness so text on top always stays legible.
/// Pure arithmetic on pixels, so it is tested here and computes the same numbers as Android.
public enum ArtTint {
    /// Bronze's hue, for a cover with no usable colour (greyscale, black, white)
    public static let bronzeHue = 36.0
    static let bins = 12

    /// Hues in degrees (0 ..< 360), strongest first, from [rgba]: 8-bit RGBA pixels, as a cover
    /// downsampled to 64x64 gives them. Near-greys are skipped (saturation under 0.25 or value
    /// under 0.2: they carry a faint hue that isn't the cover's colour, so a silver helmet read
    /// blue); the rest weigh saturation squared times value in a 12-bin hue histogram. The top bin
    /// is taken, then the next two at least 2 bins away from every chosen bin, each holding over
    /// 4% of the total. A bin's hue is its centre. The same numbers as Android's ArtTint.kt.
    public static func hues(rgba: [UInt8]) -> [Double] {
        var weight = [Double](repeating: 0, count: bins)
        for p in 0..<(rgba.count / 4) {
            let r = Double(rgba[p * 4]) / 255, g = Double(rgba[p * 4 + 1]) / 255, b = Double(rgba[p * 4 + 2]) / 255
            let (h, s, v) = hsv(r: r, g: g, b: b)
            guard s >= 0.25, v >= 0.2 else { continue }
            weight[min(Int(h / 30), bins - 1)] += s * s * v
        }
        return pick(weight)
    }

    /// The bins to keep, as hues; bronze when no colour is left
    static func pick(_ weight: [Double]) -> [Double] {
        let total = weight.reduce(0, +)
        guard total > 0 else { return [bronzeHue] }
        var chosen: [Int] = []
        for bin in weight.indices.sorted(by: { weight[$0] > weight[$1] }) where chosen.count < 3 {
            if weight[bin] > total * 0.04, chosen.allSatisfy({ distance($0, bin) >= 2 }) { chosen.append(bin) }
        }
        return chosen.isEmpty ? [bronzeHue] : chosen.map { Double($0) * 30 + 15 }
    }

    /// Bins apart around the colour wheel: bin 0 and bin 11 are neighbours
    static func distance(_ a: Int, _ b: Int) -> Int {
        let d = abs(a - b)
        return min(d, bins - d)
    }

    /// RGB (0...1) to hue in degrees, saturation and value (0...1)
    public static func hsv(r: Double, g: Double, b: Double) -> (h: Double, s: Double, v: Double) {
        let maxC = max(r, g, b), minC = min(r, g, b), delta = maxC - minC
        let s = maxC == 0 ? 0 : delta / maxC
        guard delta > 0 else { return (0, s, maxC) }
        var h: Double
        if maxC == r { h = 60 * ((g - b) / delta).truncatingRemainder(dividingBy: 6) }
        else if maxC == g { h = 60 * ((b - r) / delta + 2) }
        else { h = 60 * ((r - g) / delta + 4) }
        if h < 0 { h += 360 }
        return (h, s, maxC)
    }

    /// Hue in degrees, saturation and value (0...1) to RGB (0...1)
    public static func rgb(h: Double, s: Double, v: Double) -> (r: Double, g: Double, b: Double) {
        let h = (h.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        let c = v * s, x = c * (1 - abs((h / 60).truncatingRemainder(dividingBy: 2) - 1)), m = v - c
        let (r, g, b): (Double, Double, Double) = switch Int(h / 60) {
        case 0: (c, x, 0)
        case 1: (x, c, 0)
        case 2: (0, c, x)
        case 3: (0, x, c)
        case 4: (x, 0, c)
        default: (c, 0, x)
        }
        return (r + m, g + m, b + m)
    }

    /// WCAG relative luminance of an sRGB colour (0...1 channels)
    public static func luminance(r: Double, g: Double, b: Double) -> Double {
        func linear(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    /// WCAG contrast ratio between two luminances
    public static func contrast(_ a: Double, _ b: Double) -> Double {
        (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}
