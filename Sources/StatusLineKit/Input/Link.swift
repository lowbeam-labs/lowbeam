import Foundation

/// An https address that is safe inside an escape sequence. Anything else makes no link.
struct Link: Equatable {
    let address: String

    init?(_ address: String) {
        guard let parts = URLComponents(string: address) else { return nil }
        self.init(parts)
    }

    /// A host without a dot is an SSH alias, which a browser cannot open.
    init?(host: String, path: String) {
        let isHostName = host.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || ".-".contains($0)) }
        // The name of an alias can look like a host: "github.com-work". The last part of a real one has no hyphen,
        // unless it stands for letters outside ASCII.
        let end = host.split(separator: ".").last ?? ""
        guard isHostName, host.contains("."), !end.contains("-") || end.hasPrefix("xn--") else { return nil }
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = host
        parts.path = path
        self.init(parts)
    }

    private init?(_ parts: URLComponents) {
        guard parts.scheme?.lowercased() == "https", parts.host?.isEmpty == false, let address = parts.string,
            address.utf8.allSatisfy({ (0x21...0x7E).contains($0) })
        else { return nil }
        self.address = address
    }
}
