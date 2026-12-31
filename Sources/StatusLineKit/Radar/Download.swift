import Foundation

/// Gets a public page with curl, which is part of macOS: over https alone, also where it is sent on, with nothing but
/// its address and without the settings of the user.
enum Download {
    enum Answer: Equatable {
        /// The page, and the mark by which the server knows this version of it.
        case page(Data, mark: String?)
        case unchanged
    }

    static let timeout: Duration = .seconds(40)

    static func get(_ address: String, mark: String?) -> Answer? {
        guard case .finished(succeeded: true, let output) = command(address, mark: mark).run(in: "/", timeout: timeout)
        else { return nil }
        return answer(in: output)
    }

    static func command(_ address: String, mark: String?) -> Command {
        Command(
            [
                "/usr/bin/curl", "--disable", "--silent", "--location", "--proto", "=https", "--proto-redir", "=https",
                "--max-time", "30", "--max-filesize", "\(10 << 20)", "--compressed", "--user-agent",
                "lowbeam", "--write-out", #"\n%{http_code} %header{etag}"#,
            ] + (mark.map { ["--header", "If-None-Match: \($0)"] } ?? []) + ["--url", address])
    }

    /// The page, and in a last line the status and the mark.
    static func answer(in output: [UInt8]) -> Answer? {
        guard let end = output.lastIndex(of: UInt8(ascii: "\n")) else { return nil }
        let line = String(decoding: output[(end + 1)...], as: UTF8.self)
        let parts = line.split(separator: " ", maxSplits: 1)
        switch parts.first {
        case "200":
            // It comes back in a header of the next request.
            let mark = parts.dropFirst().first.map(String.init)
            let isSafe = mark?.utf8.allSatisfy { (0x20...0x7E).contains($0) } == true && (mark?.count ?? 0) <= 200
            return .page(Data(output[..<end]), mark: isSafe ? mark : nil)
        case "304": return .unchanged
        default: return nil
        }
    }
}
