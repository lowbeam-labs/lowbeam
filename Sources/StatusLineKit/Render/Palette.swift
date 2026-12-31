/// The colors of the tones on one background. Every one of them has a contrast of at least 4.5:1 against it, in both
/// color depths; `PaletteTests` measures that.
struct Palette: Equatable {
    /// What somebody can give a color of their own, by the names that they know it by.
    enum Name: String, CaseIterable {
        case text, quiet, model, branch, good, warning, critical
        case limitGood = "limit good"
        case limitWarning = "limit warning"
        case limitCritical = "limit critical"
    }

    struct Color: Equatable {
        var red: UInt8
        var green: UInt8
        var blue: UInt8
        /// Its nearest relative among the terminal's 256 indexed colors.
        var index: UInt8

        init(_ hex: UInt32, _ index: UInt8) {
            red = UInt8(hex >> 16 & 0xFF)
            green = UInt8(hex >> 8 & 0xFF)
            blue = UInt8(hex & 0xFF)
            self.index = index
        }

        /// Such as #4C8DFF, or #48F for the same in short.
        init?(_ text: String) {
            var digits = text.hasPrefix("#") ? String(text.dropFirst()) : text
            if digits.count == 3 { digits = digits.map { "\($0)\($0)" }.joined() }
            // A sign would pass for a number, too.
            guard digits.count == 6, digits.allSatisfy(\.isHexDigit), let hex = UInt32(digits, radix: 16) else {
                return nil
            }
            self.init(hex, 0)
            index = nearestIndex
        }

        /// Every terminal has the colors from 16 on: a cube of 6 × 6 × 6, then a ramp of grays.
        private var nearestIndex: UInt8 {
            let steps = [0, 95, 135, 175, 215, 255]
            let cube = steps.flatMap { red in steps.flatMap { green in steps.map { [red, green, $0] } } }
            let colors = cube + (0..<24).map { [Int](repeating: 8 + $0 * 10, count: 3) }
            let own = [Int(red), Int(green), Int(blue)]
            let distances = colors.map { zip($0, own).reduce(0) { $0 + ($1.0 - $1.1) * ($1.0 - $1.1) } }
            return UInt8(16 + (distances.indices.min { distances[$0] < distances[$1] } ?? 0))
        }
    }

    /// A green, a yellow and a red.
    struct Shades: Equatable {
        var good: Color
        var warning: Color
        var critical: Color

        subscript(level: Level) -> Color {
            switch level {
            case .good: good
            case .warning: warning
            case .critical: critical
            }
        }
    }

    /// Nil for the one that the terminal gives to every text.
    var primary: Color?
    var quiet: Color
    var model: Color
    var branch: Color
    /// The light shades.
    var state: Shades
    /// The deep ones, far enough from the light ones to be told apart at a glance; `PaletteTests` measures that, too.
    var limit: Shades
    /// What the colors are chosen for, if that is known. Only `--demo` paints it.
    var background: Color?

    /// With a color of somebody's own in it.
    mutating func set(_ name: Name, to color: Color) {
        switch name {
        case .text: primary = color
        case .quiet: quiet = color
        case .model: model = color
        case .branch: branch = color
        case .good: state.good = color
        case .warning: state.warning = color
        case .critical: state.critical = color
        case .limitGood: limit.good = color
        case .limitWarning: limit.warning = color
        case .limitCritical: limit.critical = color
        }
    }

    subscript(tone: Tone) -> Color? {
        switch tone {
        case .label, .primary: primary
        case .quiet: quiet
        case .model: model
        case .branch: branch
        case .added: state.good
        case .removed: state.critical
        case .state(let level), .verdict(let level): state[level]
        case .limit(let level): limit[level]
        }
    }

    static let dark = Palette(
        primary: Color(0xE8E6E3, 254),
        quiet: Color(0x8E8E8E, 246),
        model: Color(0x7FE3DC, 116),
        branch: Color(0xB197FC, 141),
        state: Shades(good: Color(0xA8E63C, 148), warning: Color(0xFFF066, 227), critical: Color(0xFF8F80, 210)),
        limit: Shades(good: Color(0x1FBF8A, 36), warning: Color(0xFFB020, 214), critical: Color(0xFF3355, 167)),
        background: Color(0x1E1E1E, 234))

    static let light = Palette(
        primary: Color(0x24292F, 235),
        quiet: Color(0x6A6A6A, 242),
        model: Color(0x00716B, 23),
        branch: Color(0x6B3FD4, 56),
        state: Shades(good: Color(0x587D00, 28), warning: Color(0x876A00, 58), critical: Color(0xCF3527, 160)),
        limit: Shades(good: Color(0x005C32, 22), warning: Color(0x753500, 130), critical: Color(0x960036, 88)),
        background: Color(0xFFFFFF, 231))

    /// For a window that can be dark or light. What has a color can be read on both, though not as well as in the
    /// palette for that one; everything else has the color that the terminal itself gives to texts.
    static let neutral = Palette(
        primary: nil,
        quiet: Color(0x7F7F7F, 244),
        model: Color(0x008F96, 30),
        branch: Color(0x8F5CF0, 99),
        state: Shades(good: Color(0x549000, 64), warning: Color(0x9F7E00, 136), critical: Color(0xE2483A, 167)),
        limit: Shades(good: Color(0x009366, 29), warning: Color(0xC96900, 130), critical: Color(0xEB0A5F, 197)),
        background: nil)

    /// What goes with a theme of Claude Code, which the user has chosen to go with the window. It does not say what it
    /// has found out itself about that: https://code.claude.com/docs/en/settings-reference#theme
    static func matching(theme: String?) -> Palette {
        switch theme {
        case let theme? where theme.hasPrefix("light"): .light
        case let theme? where theme.hasPrefix("dark"): .dark
        default: .neutral
        }
    }
}
