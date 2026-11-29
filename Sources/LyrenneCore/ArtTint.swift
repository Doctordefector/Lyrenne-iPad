import Foundation

/// The "room colour" of docs/LYRENNE_LOOK.md: up to three hues taken from a cover, which the app
/// then shows at its own saturation and brightness so text on top always stays legible.
/// Pure arithmetic on pixels, so it is tested here and computes the same numbers as Android.
public enum ArtTint {
    /// Bronze's hue, for a cover with no usable colour (greyscale, black, white)
    public static let bronzeHue = 36.0
    static let bins = 12

    /// Hues in degrees (0 ..< 360), strongest first, from [rgba]: 8-bit RGBA pixels, as a cover
    /// downsampled to 64x64 gives them. Each pixel weighs its saturation times its value, so greys
    /// count for almost nothing. The top bin is taken, then the next two bins at least 2 bins away
    /// from every bin already chosen. A bin's hue is the weighted mean hue of its pixels.
    public static func hues(rgba: [UInt8]) -> [Double] {
        let count = rgba.count / 4
        guard count > 0 else { return [bronzeHue] }
        var weight = [Double](repeating: 0, count: bins)
        var x = [Double](repeating: 0, count: bins), y = [Double](repeating: 0, count: bins)
        for p in 0..<count {
            let r = Double(rgba[p * 4]) / 255, g = Double(rgba[p * 4 + 1]) / 255, b = Double(rgba[p * 4 + 2]) / 255
            let (h, s, v) = hsv(r: r, g: g, b: b)
            let w = s * v
            guard w > 0 else { continue }
            let bin = min(Int(h / 30), bins - 1)
            weight[bin] += w
            x[bin] += w * cos(h * .pi / 180)
            y[bin] += w * sin(h * .pi / 180)
        }
        let total = weight.reduce(0, +)
        // Under 2% colour on average: a greyscale cover
        guard total > Double(count) * 0.02 else { return [bronzeHue] }
        let order = weight.indices.sorted { weight[$0] > weight[$1] }
        var chosen: [Int] = []
        for bin in order where weight[bin] > 0 {
            if chosen.isEmpty {
                chosen.append(bin)
            } else if weight[bin] >= weight[chosen[0]] * 0.05,
                      chosen.allSatisfy({ distance($0, bin) >= 2 }) {
                chosen.append(bin)
            }
            if chosen.count == 3 { break }
        }
        return chosen.map { bin in
            guard x[bin] != 0 || y[bin] != 0 else { return Double(bin) * 30 + 15 }
            let deg = atan2(y[bin], x[bin]) * 180 / .pi
            return deg < 0 ? deg + 360 : deg
        }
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
