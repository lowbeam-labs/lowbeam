import Foundation
import Testing

@testable import StatusLineKit

struct PaletteTests {
    private static let tones: [Tone] =
        [.label, .primary, .quiet, .model, .branch, .added, .removed] + Level.allCases.map(Tone.state)
        + Level.allCases.map(Tone.limit) + Level.allCases.map(Tone.verdict)

    @Test("Every tone has a contrast of at least 4.5 to 1 in both color depths", arguments: tones)
    func contrast(tone: Tone) throws {
        for (palette, background) in [(Palette.dark, 0x1E), (.light, 0xFF)] {
            let (color, gray) = (try #require(palette[tone]), [Double](repeating: Double(background), count: 3))
            #expect(contrast(of: rgb(color), on: gray) >= 4.5)
            #expect(contrast(of: rgb(index: color.index), on: gray) >= 4.5)
        }
    }

    @Test("Where nobody knows the window, everything can be read on black, on dark gray and on white", arguments: tones)
    func neutralContrast(tone: Tone) {
        // What has no color of its own is written as every other text there.
        guard let color = Palette.neutral[tone] else {
            #expect([.label, .primary].contains(tone))
            return
        }
        for background in [0.0, 0x1E, 0xFF] {
            let gray = [Double](repeating: background, count: 3)
            // No color reaches more than 4.1 on dark gray and on white at the same time.
            #expect(contrast(of: rgb(color), on: gray) >= 3.7)
            #expect(contrast(of: rgb(index: color.index), on: gray) >= 3.3)
        }
    }

    @Test("A color of the user's own is found among the 256 of every terminal, or the nearest one to it")
    func ownColors() {
        for index in UInt8(16)...255 {
            let color = rgb(index: index).map { Int($0) }
            let text = "#" + color.map { ($0 < 16 ? "0" : "") + String($0, radix: 16) }.joined()
            #expect(Palette.Color(text).map { rgb(index: $0.index) } == rgb(index: index))
        }
        #expect(Palette.Color("#4C8DFF") == .init(0x4C8DFF, 69))
        #expect(Palette.Color("48f") == .init(0x4488FF, 69))
        for text in ["", "#", "#12345", "#1234567", "blue", "#+12345", "#12 456", "＃123456"] {
            #expect(Palette.Color(text) == nil)
        }
    }

    @Test("Everything that can have a color of its own gets it, and nothing else changes")
    func names() {
        let own = Palette.Color(0x010203, 16)
        let tones: [Palette.Name: [Tone]] = [
            .text: [.label, .primary], .quiet: [.quiet], .model: [.model], .branch: [.branch],
            .good: [.added, .state(.good), .verdict(.good)], .warning: [.state(.warning), .verdict(.warning)],
            .critical: [.removed, .state(.critical), .verdict(.critical)], .limitGood: [.limit(.good)],
            .limitWarning: [.limit(.warning)], .limitCritical: [.limit(.critical)],
        ]
        #expect(Set(tones.keys) == Set(Palette.Name.allCases))
        for (name, colored) in tones {
            var palette = Palette.dark
            palette.set(name, to: own)
            #expect(Self.tones.filter { palette[$0] == own } == Self.tones.filter(colored.contains))
            #expect(Self.tones.allSatisfy { palette[$0] == own || palette[$0] == Palette.dark[$0] })
        }
    }

    @Test(
        "The shades of a limit are easy to tell from those of the context, and still a green, a yellow and a red",
        arguments: zip(Level.allCases, [115...170.0, 50...112, 5...35]))
    func shades(level: Level, hues: ClosedRange<Double>) {
        for (palette, least) in [(Palette.dark, 15.0), (.light, 12), (.neutral, 8)] {
            let (state, limit) = (palette.state[level], palette.limit[level])
            // From 15 on, colors are easy to tell apart. On white they have to be dark, which leaves less room, and
            // where they have to be neither dark nor light there is the least.
            #expect(distance(rgb(state), rgb(limit)) >= least)
            #expect(distance(rgb(index: state.index), rgb(index: limit.index)) >= 8)
            #expect(hues.contains(hue(rgb(state))) && hues.contains(hue(rgb(limit))))
        }
    }

    @Test("No level looks like another one, in the same shades or in the others")
    func levels() {
        for palette in [Palette.dark, .light, .neutral] {
            for (one, other) in [(Level.good, Level.warning), (.warning, .critical), (.good, .critical)] {
                for colors in [
                    (palette.state[one], palette.state[other]), (palette.limit[one], palette.limit[other]),
                    (palette.state[one], palette.limit[other]), (palette.limit[one], palette.state[other]),
                ] { #expect(distance(rgb(colors.0), rgb(colors.1)) >= 8) }
            }
        }
    }

    /// Lightness, and how far a color is from gray toward red and toward yellow, in the color space OKLab.
    private func lab(_ color: [Double]) -> [Double] {
        let light = color.map { $0 / 255 }.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        let product = { (rows: [[Double]], vector: [Double]) in
            rows.map { row in zip(row, vector).reduce(0) { $0 + $1.0 * $1.1 } }
        }
        let cones = product(
            [
                [0.4122214708, 0.5363325363, 0.0514459929], [0.2119034982, 0.6806995451, 0.1073969566],
                [0.0883024619, 0.2817188376, 0.6299787005],
            ], light)
        return product(
            [
                [0.2104542553, 0.7936177850, -0.0040720468], [1.9779984951, -2.4285922050, 0.4505937099],
                [0.0259040371, 0.7827717662, -0.8086757660],
            ], cones.map { cbrt($0) })
    }

    private func distance(_ one: [Double], _ other: [Double]) -> Double {
        100 * zip(lab(one), lab(other)).reduce(0) { $0 + pow($1.0 - $1.1, 2) }.squareRoot()
    }

    /// In degrees: about 25 for red, 90 for yellow and 145 for green.
    private func hue(_ color: [Double]) -> Double {
        let lab = lab(color)
        return (atan2(lab[2], lab[1]) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }

    /// As WCAG 2 defines it.
    private func contrast(of text: [Double], on background: [Double]) -> Double {
        let luminances = [text, background].map { color in
            zip([0.2126, 0.7152, 0.0722], color).reduce(0) { sum, channel in
                let value = channel.1 / 255
                return sum + channel.0 * (value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4))
            }
        }
        return (luminances.reduce(0, max) + 0.05) / (luminances.reduce(1, min) + 0.05)
    }

    private func rgb(_ color: Palette.Color) -> [Double] {
        [color.red, color.green, color.blue].map(Double.init)
    }

    /// The colors a terminal gives the indexes from 16 up: a cube of 6 × 6 × 6, then a ramp of grays.
    private func rgb(index: UInt8) -> [Double] {
        let steps = [0.0, 95, 135, 175, 215, 255]
        let cube = Int(index) - 16
        return index < 232
            ? [steps[cube / 36], steps[cube / 6 % 6], steps[cube % 6]]
            : [Double](repeating: Double(8 + (Int(index) - 232) * 10), count: 3)
    }
}
