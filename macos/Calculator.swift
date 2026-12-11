import AppKit

struct CalculatorAnswer {
    static let title = "Calculator"
    static let copyTitle = "Copy Answer"
    static let rowHeight: CGFloat = 124
    let expression: String
    let answer: String
    let operation: String
    let detail: String

    func copy(to board: NSPasteboard = .general) -> Bool {
        board.clearContents()
        return board.setString(answer, forType: .string)
    }

    var card: NSView {
        let content = NSView()
        let left = column(expression, operation)
        let right = column(answer, detail)
        let arrow = NSTextField(labelWithString: "→")
        arrow.font = .systemFont(ofSize: NSFont.systemFontSize * 2)
        for view in [left, right, arrow] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            arrow.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            arrow.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            left.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            left.trailingAnchor.constraint(equalTo: arrow.leadingAnchor),
            right.leadingAnchor.constraint(equalTo: arrow.trailingAnchor),
            right.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            left.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            right.centerYAnchor.constraint(equalTo: content.centerYAnchor)
        ])
        return content
    }

    private func column(_ value: String, _ caption: String) -> NSStackView {
        let label = NSTextField(labelWithString: value)
        label.lineBreakMode = .byTruncatingMiddle
        label.font = .boldSystemFont(ofSize: NSFont.systemFontSize * 2)
        let tag = NSTextField(labelWithString: caption)
        tag.textColor = .secondaryLabelColor
        let column = NSStackView(views: [label, tag])
        column.orientation = .vertical
        column.spacing = NSFont.systemFontSize
        column.alignment = .centerX
        return column
    }

    private static let decimalPointPattern = #"(?<=\d)\.(?=\d)"#
    private static let unitNames: [String: Unit] = [
        "ft": UnitLength.feet, "m": UnitLength.meters, "cm": UnitLength.centimeters,
        "mi": UnitLength.miles, "km": UnitLength.kilometers, "in": UnitLength.inches,
        "g": UnitMass.grams, "kg": UnitMass.kilograms, "lb": UnitMass.pounds,
        "°C": UnitTemperature.celsius, "°F": UnitTemperature.fahrenheit, "K": UnitTemperature.kelvin
    ]

    static func calendarDays(_ query: String, now: Date = Date(), local: TimeZone = .current) -> Self? {
        guard let first = query.first(where: { !$0.isWhitespace }), "dDwW".contains(first) else { return nil }
        let seconds = Int64(now.timeIntervalSince1970.rounded(.down))
        guard let result = calculateCalendarDays(input: query, nowSeconds: seconds, localOffset: Int32(local.secondsFromGMT(for: now))) else { return nil }
        let unit = result.weekdays ? "workday" : "day"
        let answer = String(result.count) + " " + unit + (abs(result.count) == 1 ? "" : "s")
        return Self(expression: query, answer: answer, operation: "Calendar", detail: result.target)
    }

    static func timeZone(_ query: String, now: Date = Date(), local: TimeZone = .current, locale: Locale = .current) -> Self? {
        guard let result = calculateTimeZone(input: query, nowSeconds: Int64(now.timeIntervalSince1970.rounded(.down)), localZone: local.identifier) else { return nil }
        let date = Date(timeIntervalSince1970: TimeInterval(result.instant))
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = TimeZone(secondsFromGMT: Int(result.sourceOffset))
        formatter.setLocalizedDateFormatFromTemplate("EEEEdMMMMjm")
        let source = formatter.string(from: date)
        formatter.dateFormat = "O"
        let caption = source + ", " + formatter.string(from: date)
        formatter.timeZone = TimeZone(secondsFromGMT: Int(result.destinationOffset))
        let offset = formatter.string(from: date)
        var detail = offset
        if result.dayDifference != 0 {
            formatter.setLocalizedDateFormatFromTemplate("yMMMd")
            detail = formatter.string(from: date) + " · " + offset
        }
        return Self(expression: query, answer: result.answer, operation: caption, detail: detail)
    }

    static func units(_ query: String, locale: Locale = .current) -> Self? {
        guard let result = convertUnits(input: query) else { return nil }
        let formatter = MeasurementFormatter()
        formatter.locale = locale
        formatter.unitStyle = .long
        func caption(_ symbol: String) -> String {
            unitNames[symbol].map { formatter.string(from: $0).capitalized } ?? symbol
        }
        let answer = result.answer.replacingOccurrences(of: decimalPointPattern, with: locale.decimalSeparator ?? ".", options: .regularExpression)
        return Self(expression: query, answer: answer, operation: caption(result.source), detail: caption(result.destination))
    }

    static func arithmetic(_ query: String) -> Self? {
        if let value = calculatePercentage(input: query) {
            return Self(expression: query, answer: value.answer, operation: value.operation, detail: Self.title)
        }
        guard let answer = calculate(input: query) else { return nil }
        let formatter = NumberFormatter()
        formatter.numberStyle = .spellOut
        let spoken = Double(answer).flatMap { formatter.string(from: NSNumber(value: $0)) } ?? answer
        let operations: [(Character, String)] = [("*", "Product"), ("/", "Quotient"), ("+", "Sum"), ("-", "Difference"), ("^", "Power")]
        let found = operations.filter { query.contains($0.0) }
        return Self(expression: query, answer: answer, operation: found.count == 1 ? found[0].1 : "Expression", detail: spoken.capitalized)
    }
}

struct ExchangeRates: Codable {
    let base: String
    let date: String
    let rates: [String: Double]

    func convert(_ query: CurrencyQuery) -> Double? {
        let source = query.source == base ? 1 : rates[query.source]
        let destination = query.destination == base ? 1 : rates[query.destination]
        guard let source, let destination, source > 0, destination > 0 else { return nil }
        let value = query.amount / source * destination
        return value.isFinite ? value : nil
    }
}

final class CurrencyCalculator {
    private struct Cache: Codable {
        let saved: Date
        let rates: ExchangeRates
    }
    private static let key = "calculatorReferenceRates"
    private static let endpoint = URL(string: "https://api.frankfurter.dev/v1/latest")!
    private static let freshness: TimeInterval = 60 * 60 * 6
    private static let retry: TimeInterval = 60
    private let defaults: UserDefaults
    private let session: URLSession
    private var cache: Cache?
    private var pending = false
    private var nextAttempt = Date.distantPast

    init(defaults: UserDefaults = .standard, session: URLSession = .shared) {
        self.defaults = defaults
        self.session = session
        cache = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Cache.self, from: $0) }
    }

    func evaluate(_ query: CurrencyQuery, refresh: @escaping () -> Void) -> (answer: CalculatorAnswer?, status: String?) {
        if cache.map({ Date().timeIntervalSince($0.saved) >= Self.freshness }) ?? true,
           !pending, Date() >= nextAttempt {
            pending = true
            session.dataTask(with: Self.endpoint) { [weak self] data, response, _ in
                let ok = (response as? HTTPURLResponse)?.statusCode == 200
                let decoded = ok ? data.flatMap { try? JSONDecoder().decode(ExchangeRates.self, from: $0) } : nil
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.nextAttempt = Date().addingTimeInterval(Self.retry)
                    if let decoded, !decoded.date.isEmpty, !decoded.rates.isEmpty {
                        let snapshot = Cache(saved: Date(), rates: decoded)
                        self.cache = snapshot
                        if let data = try? JSONEncoder().encode(snapshot) { self.defaults.set(data, forKey: Self.key) }
                    }
                    self.pending = false
                    refresh()
                }
            }.resume()
        }
        guard let cache else { return (nil, pending ? "Loading exchange rates…" : "Exchange rates unavailable") }
        guard let value = cache.rates.convert(query) else { return (nil, "Currency pair unavailable") }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.maximumFractionDigits = 2
        guard let result = formatter.string(from: NSNumber(value: value)) else { return (nil, "Currency pair unavailable") }
        let amount = NSNumber(value: query.amount).stringValue
        return (CalculatorAnswer(expression: amount.replacingOccurrences(of: #"\.0$"#, with: "", options: .regularExpression) + " " + query.source, answer: result + " " + query.destination,
                                 operation: "Currency", detail: "Rate · " + cache.rates.date), nil)
    }
}
