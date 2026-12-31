extension String {
    /// The string without anything a terminal would act on or that would hide in the line: control characters, line
    /// breaks, and invisible formatting such as the marks that reverse text direction. Nil when nothing is left to
    /// show.
    var displayable: String? {
        let shown = unicodeScalars.filter { scalar in
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator: false
            default: true
            }
        }
        let text = String(shown)
        return text.allSatisfy(\.isWhitespace) ? nil : text
    }
}
