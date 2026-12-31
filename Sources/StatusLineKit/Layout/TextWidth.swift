/// How many terminal columns text takes: two for a wide character or an emoji, none for a mark drawn over the letter
/// before it, one for everything else.
enum TextWidth {
    static func of(_ text: some Sequence<Character>) -> Int {
        text.reduce(0) { $0 + of($1) }
    }

    static func of(_ character: Character) -> Int {
        guard !character.isASCII else { return 1 }
        var width = 0
        for scalar in character.unicodeScalars {
            // Whatever else such a character is made of (a skin tone, the other half of a flag) is part of the same
            // two. U+FE0F asks for the emoji form of the scalar before it.
            if scalar == "\u{FE0F}" || isWide(scalar) { return 2 }
            if !isDrawnOver(scalar) { width += 1 }
        }
        return width
    }

    private static func isDrawnOver(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .nonspacingMark, .spacingMark, .enclosingMark: true
        default: false
        }
    }

    private static func isWide(_ scalar: Unicode.Scalar) -> Bool {
        wide.first { scalar.value <= $0.upperBound }?.contains(scalar.value) ?? false
    }

    /// East Asian Width W and F in Unicode 16, plus the letters that pair up into flags. Unassigned code points between
    /// two ranges are folded into them.
    private static let wide: [ClosedRange<UInt32>] = [
        0x1100...0x115F, 0x231A...0x231B, 0x2329...0x232A, 0x23E9...0x23EC, 0x23F0...0x23F0, 0x23F3...0x23F3,
        0x25FD...0x25FE, 0x2614...0x2615, 0x2630...0x2637, 0x2648...0x2653, 0x267F...0x267F, 0x268A...0x268F,
        0x2693...0x2693, 0x26A1...0x26A1, 0x26AA...0x26AB, 0x26BD...0x26BE, 0x26C4...0x26C5, 0x26CE...0x26CE,
        0x26D4...0x26D4, 0x26EA...0x26EA, 0x26F2...0x26F3, 0x26F5...0x26F5, 0x26FA...0x26FA, 0x26FD...0x26FD,
        0x2705...0x2705, 0x270A...0x270B, 0x2728...0x2728, 0x274C...0x274C, 0x274E...0x274E, 0x2753...0x2755,
        0x2757...0x2757, 0x2795...0x2797, 0x27B0...0x27B0, 0x27BF...0x27BF, 0x2B1B...0x2B1C, 0x2B50...0x2B50,
        0x2B55...0x2B55, 0x2E80...0x303E, 0x3041...0x3247, 0x3250...0xA4C6, 0xA960...0xA97C, 0xAC00...0xD7A3,
        0xF900...0xFAFF, 0xFE10...0xFE19, 0xFE30...0xFE6B, 0xFF01...0xFF60, 0xFFE0...0xFFE6, 0x16FE0...0x18D08,
        0x1AFF0...0x1B2FB, 0x1D300...0x1D376, 0x1F004...0x1F004, 0x1F0CF...0x1F0CF, 0x1F18E...0x1F18E,
        0x1F191...0x1F19A, 0x1F1E6...0x1F320, 0x1F32D...0x1F335, 0x1F337...0x1F37C, 0x1F37E...0x1F393,
        0x1F3A0...0x1F3CA, 0x1F3CF...0x1F3D3, 0x1F3E0...0x1F3F0, 0x1F3F4...0x1F3F4, 0x1F3F8...0x1F43E,
        0x1F440...0x1F440, 0x1F442...0x1F4FC, 0x1F4FF...0x1F53D, 0x1F54B...0x1F54E, 0x1F550...0x1F567,
        0x1F57A...0x1F57A, 0x1F595...0x1F596, 0x1F5A4...0x1F5A4, 0x1F5FB...0x1F64F, 0x1F680...0x1F6C5,
        0x1F6CC...0x1F6CC, 0x1F6D0...0x1F6D2, 0x1F6D5...0x1F6DF, 0x1F6EB...0x1F6EC, 0x1F6F4...0x1F6FC,
        0x1F7E0...0x1F7F0, 0x1F90C...0x1F93A, 0x1F93C...0x1F945, 0x1F947...0x1F9FF, 0x1FA70...0x1FAF8,
        0x20000...0x3FFFD,
    ]
}

extension String {
    /// The string cut in the middle to fit: both ends of a branch name say which one it is, its middle rarely does.
    func shortened(to columns: Int) -> String {
        guard TextWidth.of(self) > columns else { return self }
        guard columns > 0 else { return "" }
        let end = suffix(Self.characters(of: reversed(), fitting: (columns - 1) / 2))
        let start = prefix(Self.characters(of: self, fitting: columns - 1 - TextWidth.of(end)))
        return "\(start)…\(end)"
    }

    /// The string cut after a whole word to fit, for a sentence.
    func abridged(to columns: Int) -> String {
        guard TextWidth.of(self) > columns else { return self }
        let start = clipped(to: max(columns, 0))
        var words = start.lastIndex(of: " ").map { start[..<$0] } ?? start.dropLast()
        while let last = words.last, " ,;:–-(".contains(last) { words.removeLast() }
        return words + (columns > 0 ? "…" : "")
    }

    /// The string cut at its end to fit.
    func clipped(to columns: Int) -> String {
        String(prefix(Self.characters(of: self, fitting: columns)))
    }

    /// How many characters from the front of `text` fit.
    private static func characters(of text: some Sequence<Character>, fitting columns: Int) -> Int {
        var left = columns
        var count = 0
        for character in text {
            left -= TextWidth.of(character)
            guard left >= 0 else { break }
            count += 1
        }
        return count
    }
}
