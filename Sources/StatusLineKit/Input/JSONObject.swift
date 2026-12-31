import Foundation

/// A JSON object read one field at a time. A field that is missing, null or of another type reads as nil, so a surprise
/// in one field hides one segment and never the whole status line.
struct JSONObject {
    private let fields: [String: Any]

    private init(fields: [String: Any]) {
        self.fields = fields
    }

    init?(parsing data: Data) {
        guard let fields = Self.fields(in: data) ?? Self.fields(in: data.replacingHalfCharacters()) else { return nil }
        self.init(fields: fields)
    }

    /// The objects in a document that is a list, or nil when it is none. Whatever else is in it is left out.
    static func list(parsing data: Data) -> [JSONObject]? { list(try? JSONSerialization.jsonObject(with: data)) }

    private static func list(_ value: Any?) -> [JSONObject]? {
        (value as? [Any])?.compactMap { $0 as? [String: Any] }.map(JSONObject.init(fields:))
    }

    /// The same for a list in here.
    func list(_ key: String) -> [JSONObject]? { Self.list(fields[key]) }

    private static func fields(in data: Data) -> [String: Any]? {
        try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    func object(_ key: String) -> JSONObject? {
        (fields[key] as? [String: Any]).map(JSONObject.init(fields:))
    }

    func objects(_ key: String) -> [JSONObject] { list(key) ?? [] }

    var keys: [String] { fields.keys.sorted() }

    func strings(_ key: String) -> [String] {
        (fields[key] as? [Any] ?? []).compactMap { $0 as? String }
    }

    func string(_ key: String) -> String? {
        fields[key] as? String
    }

    /// The text of a message: a string, or a list of blocks of which some are text.
    func textBlocks(_ key: String) -> [String] {
        if let text = string(key) { return [text] }
        return objects(key).compactMap { $0.string("type") == "text" ? $0.string("text") : nil }
    }

    /// A string that will be shown, cleaned as `String.displayable` describes.
    func text(_ key: String) -> String? {
        string(key)?.displayable
    }

    /// A finite number of zero or more: no field this tool reads can be negative.
    func number(_ key: String) -> Double? {
        guard let number = fields[key] as? NSNumber, !number.isBoolean else { return nil }
        let value = number.doubleValue
        return value.isFinite && value >= 0 ? value : nil
    }

    /// A whole number. Nothing that is counted anywhere comes near a trillion, and all that adds up stays a number.
    func count(_ key: String) -> Int? {
        number(key).flatMap { $0 < 1e12 ? Int($0) : nil }
    }

    func bool(_ key: String) -> Bool? {
        guard let number = fields[key] as? NSNumber, number.isBoolean else { return nil }
        return number.boolValue
    }

    var strings: [String: String] {
        fields.compactMapValues { $0 as? String }
    }

    /// Those that will be shown.
    var texts: [String: String] {
        fields.compactMapValues { ($0 as? String)?.displayable }
    }
}

extension NSNumber {
    /// JSON's true and false arrive as numbers; without this check `true` would read as 1.
    fileprivate var isBoolean: Bool {
        CFGetTypeID(self) == CFBooleanGetTypeID()
    }
}
