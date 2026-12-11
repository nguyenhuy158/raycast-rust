import Foundation

enum TemporalPlaceholder: String, CaseIterable {
    case date, time, datetime, day
    static let names = allCases.map(\.rawValue).joined(separator: "|")
    private enum Field: String { case format, offset, locale }
    private static let offsetPart = #"[+-][0-9]+[mhdMy]"#
    private static let offsetValue = #"(?:\#(offsetPart)|"\#(offsetPart)(?: +\#(offsetPart))*")"#
    private static let localeAttribute = #"locale="(?<locale>[a-zA-Z0-9-]+)""#
    private static let unicodeExtension = "-u-"
    private static let languageTag = try! NSRegularExpression(pattern: #"^[a-z]{2,3}(?:-[a-z]{4})?(?:-[a-z]{2}|-[0-9]{3})?$"#)
    private static let unicodeOptions = try! NSRegularExpression(pattern: #"^(?:[a-z0-9]{3,8}(?:-|$))*(?:[a-z0-9][a-z](?:-[a-z0-9]{3,8})*(?:-|$))*$"#)
    private static let systemLocales = Set(Locale.availableIdentifiers.map { $0.replacingOccurrences(of: "_", with: "-").lowercased() })
    static let attribute = #"format="(?<format>[^"\r\n]+)"|offset=(?<offset>\#(offsetValue))|\#(localeAttribute)"#
    private static let optionsPattern = try! NSRegularExpression(pattern: #"\A(?: +(?:\#(attribute)))*\z"#)
    private static let attributePattern = try! NSRegularExpression(pattern: attribute)
    private static let fixedLocale = Locale(identifier: "en_US_POSIX")
    private static let weekdayTemplate = "EEEE"
    private static let offsetComponents: [Character: Calendar.Component] = ["m": .minute, "h": .hour, "d": .day, "M": .month, "y": .year]
    private static func supportedLocale(_ identifier: String) -> Locale? {
        let parts = identifier.lowercased().components(separatedBy: unicodeExtension)
        guard let base = parts.first else { return nil }
        if !systemLocales.contains(base) {
            guard #available(macOS 13, *),
                  languageTag.firstMatch(in: base, range: NSRange(base.startIndex..., in: base)) != nil,
                  systemLocales.contains(Locale.Language(identifier: base).minimalIdentifier.lowercased()) else { return nil }
        }
        if parts.count > 1 {
            let options = parts[1]
            let range = NSRange(options.startIndex..., in: options)
            guard parts.count == 2, !options.isEmpty, !options.hasSuffix("-"),
                  unicodeOptions.firstMatch(in: options, range: range) != nil else { return nil }
        }
        return Locale(identifier: identifier)
    }

    func render(attributes: String, date: Date, zone: TimeZone) -> String? {
        let range = NSRange(attributes.startIndex..., in: attributes)
        guard attributes.isEmpty || Self.optionsPattern.firstMatch(in: attributes, range: range) != nil else { return nil }
        var calendar = Calendar.current
        calendar.timeZone = zone
        let source = attributes as NSString
        var format: String?
        var offset: String?
        var locale: Locale?
        for part in Self.attributePattern.matches(in: attributes, range: NSRange(location: 0, length: source.length)) {
            if part.range(withName: Field.format.rawValue).location != NSNotFound {
                guard format == nil, locale == nil else { return nil }
                format = source.substring(with: part.range(withName: Field.format.rawValue))
            } else if part.range(withName: Field.locale.rawValue).location != NSNotFound {
                guard locale == nil, format == nil,
                      let supported = Self.supportedLocale(source.substring(with: part.range(withName: Field.locale.rawValue))) else { return nil }
                locale = supported
            } else {
                guard offset == nil else { return nil }
                offset = source.substring(with: part.range(withName: Field.offset.rawValue)).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            }
        }
        var shifted = date
        for step in (offset ?? "").split(separator: " ") {
            guard let unit = step.last.flatMap({ Self.offsetComponents[$0] }), let amount = Int32(step.dropLast()),
                  let next = calendar.date(byAdding: unit, value: Int(amount), to: shifted) else { return nil }
            shifted = next
        }
        let formatter = DateFormatter()
        if let format {
            formatter.locale = Self.fixedLocale
            formatter.dateFormat = format
        } else {
            if let locale { formatter.locale = locale }
            switch self {
            case .date: formatter.dateStyle = .medium
            case .time: formatter.timeStyle = .short
            case .datetime:
                formatter.dateStyle = .medium
                formatter.timeStyle = .short
            case .day: formatter.setLocalizedDateFormatFromTemplate(Self.weekdayTemplate)
            }
        }
        formatter.timeZone = zone
        return formatter.string(from: shifted)
    }
}
