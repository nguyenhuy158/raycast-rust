import Foundation
import CFNetwork

private final class LoopbackRequests: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum OllamaFailure: LocalizedError {
    case invalidResponse, remoteModel, incomplete, server(Int), message(String)
    var errorDescription: String? {
        switch self {
        case .invalidResponse: return "Ollama returned an unreadable response."
        case .remoteModel: return "Choose a locally installed model that supports chat."
        case .incomplete: return "The connection closed before the answer finished. Try again."
        case let .server(status): return "Ollama returned HTTP " + String(status) + ". Reconnect to refresh the models."
        case let .message(text): return text
        }
    }
}

final class OllamaClient {
    static let defaultPort: UInt16 = 11434
    private static let tags = "api/tags"
    private static let show = "api/show"
    private static let chat = "api/chat"
    private static let discoveryTimeout: TimeInterval = 8
    private static let responseTimeout: TimeInterval = 180
    private let base: URL
    private let session: URLSession
    private var available: Set<String> = []

    init(port: UInt16) {
        base = URL(string: "http://127.0.0.1:\(port)")!
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = Self.responseTimeout
        configuration.connectionProxyDictionary = [
            kCFNetworkProxiesHTTPEnable as String: false, kCFNetworkProxiesHTTPSEnable as String: false,
            kCFNetworkProxiesSOCKSEnable as String: false, kCFNetworkProxiesProxyAutoConfigEnable as String: false,
            kCFNetworkProxiesProxyAutoDiscoveryEnable as String: false
        ]
        session = URLSession(configuration: configuration, delegate: LoopbackRequests(), delegateQueue: nil)
    }

    private func request(_ path: String, body: [String: Any]? = nil) throws -> URLRequest {
        var request = URLRequest(url: base.appendingPathComponent(path))
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return request
    }

    private func check(_ response: URLResponse) throws {
        guard let response = response as? HTTPURLResponse else { throw OllamaFailure.invalidResponse }
        guard response.statusCode == 200 else { throw OllamaFailure.server(response.statusCode) }
    }

    func discover() async throws -> [String] {
        var query = try request(Self.tags)
        query.timeoutInterval = Self.discoveryTimeout
        let (data, response) = try await session.data(for: query)
        try check(response)
        guard let models = quickAiModels(data: data) else { throw OllamaFailure.invalidResponse }
        available = Set(models)
        return models
    }

    func answer(model: String, question: String, append: @MainActor (String) -> Void) async throws {
        guard available.contains(model) else { throw OllamaFailure.remoteModel }
        let (info, response) = try await session.data(for: request(Self.show, body: ["model": model]))
        try check(response)
        guard quickAiLocalCompletion(data: info) else { throw OllamaFailure.remoteModel }
        try Task.checkCancellation()
        let message = ["role": "user", "content": question]
        let (bytes, streamResponse) = try await session.bytes(for: request(Self.chat, body: ["model": model, "messages": [message], "stream": true]))
        defer { bytes.task.cancel() }
        try check(streamResponse)
        for try await line in bytes.lines where !line.isEmpty {
            try Task.checkCancellation()
            guard let frame = quickAiFrame(line: line) else { throw OllamaFailure.invalidResponse }
            switch frame {
            case let .failure(message): throw OllamaFailure.message(message)
            case let .answer(content, done):
                if !content.isEmpty { await append(content) }
                if done { return }
            }
        }
        throw OllamaFailure.incomplete
    }

    deinit { session.invalidateAndCancel() }
}
