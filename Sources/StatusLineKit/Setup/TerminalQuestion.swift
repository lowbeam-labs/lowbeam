import Foundation

/// A question that the user answers in the terminal with yes or no.
enum TerminalQuestion {
    /// Asks whoever sits at the terminal, also when the installer itself comes in on the standard input. Nil when
    /// nobody reads what this program writes, such as when Claude has started it.
    static func ask(_ question: String) -> Bool? {
        guard isatty(STDOUT_FILENO) == 1, let terminal = fopen("/dev/tty", "r+") else { return nil }
        defer { fclose(terminal) }
        // What somebody has typed before they could read the question is no answer to it.
        tcflush(fileno(terminal), TCIFLUSH)
        return answer(
            to: question,
            show: {
                fputs($0, terminal)
                fflush(terminal)
            },
            read: {
                var line = [CChar](repeating: 0, count: 256)
                return fgets(&line, Int32(line.count), terminal).map { String(cString: $0) }
            })
    }

    /// Return alone means yes. Nil when somebody gives no answer.
    static func answer(to question: String, show: (String) -> Void, read: () -> String?) -> Bool? {
        show("\n\(question) [Y/n] ")
        for _ in 0..<3 {
            switch read()?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case nil: return nil
            case "", "y", "yes": return true
            case "n", "no": return false
            default: show("Type y for yes or n for no: ")
            }
        }
        return nil
    }
}
