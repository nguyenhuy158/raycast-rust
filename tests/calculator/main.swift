import AppKit

final class RatesFixture: URLProtocol {
    static var requests = 0
    static var offline = false
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.requests += 1
        if Self.offline {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"base":"EUR","date":"2025-03-01","rates":{"USD":2,"JPY":300}}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

let config = URLSessionConfiguration.ephemeral
config.protocolClasses = [RatesFixture.self]
let session = URLSession(configuration: config)
let suite = UUID().uuidString
let prefs = UserDefaults(suiteName: suite)!
defer { prefs.removePersistentDomain(forName: suite) }
let query = parseCurrency(input: "100 USD to JPY")!
let calculator = CurrencyCalculator(defaults: prefs, session: session)

func waitForRefresh(_ calculator: CurrencyCalculator) {
    var finished = false
    _ = calculator.evaluate(query) { finished = true }
    _ = calculator.evaluate(query) {}
    let deadline = Date().addingTimeInterval(5)
    while !finished && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
    precondition(finished)
}

waitForRefresh(calculator)
let result = calculator.evaluate(query) {}.answer!
precondition(result.answer == "15000 JPY" && result.detail.contains("2025-03-01"))
let board = NSPasteboard.withUniqueName()
defer { board.releaseGlobally() }
let bill = CalculatorAnswer.arithmetic("25% off $60 split 3")!
precondition(bill.copy(to: board) && board.string(forType: .string) == "$15.00")
precondition(bill.operation == "Discount per person")
precondition(CalculatorAnswer.arithmetic("24*7")!.copy(to: board))
precondition(board.string(forType: .string) == "168")
precondition(CalculatorAnswer.units("10ft in m", locale: Locale(identifier: "en_US"))!.copy(to: board))
precondition(board.string(forType: .string) == "3.048 m")
precondition(CalculatorAnswer.units("10ft in m", locale: Locale(identifier: "vi_VN"))!.answer == "3,048 m")
let winter = ISO8601DateFormatter().date(from: "2026-12-11T12:00:00Z")!
let utc = TimeZone(identifier: "UTC")!
let london = CalculatorAnswer.timeZone("5pm ldn in sf", now: winter, local: utc, locale: Locale(identifier: "en_US"))!
precondition(london.answer == "09:00" && london.detail.contains("8"))
precondition(london.copy(to: board) && board.string(forType: .string) == "09:00")
let tomorrow = CalculatorAnswer.timeZone("11pm ldn in tokyo", now: winter, local: utc, locale: Locale(identifier: "en_US"))!
precondition(tomorrow.answer == "08:00" && tomorrow.detail.contains("Dec 12"))
let count = CalculatorAnswer.calendarDays("days until 31 Mar", now: winter, local: utc)!
precondition(count.answer == "110 days" && count.detail == "2027-03-31")
precondition(count.copy(to: board) && board.string(forType: .string) == "110 days")
let december30 = ISO8601DateFormatter().date(from: "2026-12-30T12:00:00Z")!
precondition(CalculatorAnswer.calendarDays("workdays left in this month", now: december30, local: utc)?.answer == "1 workday")
RatesFixture.offline = true
let reopened = CurrencyCalculator(defaults: prefs, session: session)
precondition(reopened.evaluate(query) {}.answer?.answer == result.answer && RatesFixture.requests == 1)
let cacheKey = "calculatorReferenceRates"
var cached = try JSONSerialization.jsonObject(with: prefs.data(forKey: cacheKey)!) as! [String: Any]
cached["saved"] = Date.distantPast.timeIntervalSinceReferenceDate
prefs.set(try JSONSerialization.data(withJSONObject: cached), forKey: cacheKey)
let stale = CurrencyCalculator(defaults: prefs, session: session)
waitForRefresh(stale)
precondition(stale.evaluate(query) {}.answer?.answer == result.answer && RatesFixture.requests == 2)
prefs.removeObject(forKey: cacheKey)
let disconnected = CurrencyCalculator(defaults: prefs, session: session)
waitForRefresh(disconnected)
precondition(disconnected.evaluate(query) {}.status == "Exchange rates unavailable" && RatesFixture.requests == 3)
print("Calculator copy, request coalescing, live snapshot, offline cache and cold offline fallback passed.")
