import Foundation

enum PlaceholderModifier: String, CaseIterable {
    case uppercase, lowercase, trim, raw
    case percentEncode = "percent-encode"
    case jsonStringify = "json-stringify"

    static let names = allCases.map(\.rawValue).joined(separator: "|")
    static let chainPattern = #"(?: *\| *(?:\#(names)))*"#
    static let separator: Character = "|"
    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()")

    func apply(to value: String) -> String? {
        switch self {
        case .uppercase: return value.uppercased()
        case .lowercase: return value.lowercased()
        case .trim: return value.trimmingCharacters(in: .whitespacesAndNewlines)
        case .raw: return value
        case .percentEncode: return value.addingPercentEncoding(withAllowedCharacters: Self.unreserved)
        case .jsonStringify:
            let encoder = JSONEncoder()
            encoder.outputFormatting = .withoutEscapingSlashes
            return (try? encoder.encode(value)).flatMap { String(data: $0, encoding: .utf8) }
        }
    }
}
