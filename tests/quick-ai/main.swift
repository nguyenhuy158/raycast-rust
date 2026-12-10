import Foundation

let port = UInt16(CommandLine.arguments.last!)!
Task { @MainActor in
    let client = OllamaClient(port: port)
    do {
        let names = try await client.discover()
        precondition(names == ["alias", "fixture-writer"])
        var parts: [String] = []
        try await client.answer(model: "fixture-writer", question: "What are the steps for a local release?") { parts.append($0) }
        precondition(parts == ["Build the app. ", "Run the checks. ", "Verify the release."])
        for (model, prompt) in [("alias", "private"), ("writer:cloud", "private"), ("fixture-writer", "incomplete"), ("fixture-writer", "redirect"), ("fixture-writer", "error")] {
            do { try await client.answer(model: model, question: prompt) { _ in }; fatalError("Expected failure") }
            catch OllamaFailure.remoteModel where model != "fixture-writer" {}
            catch OllamaFailure.incomplete where prompt == "incomplete" {}
            catch OllamaFailure.server(307) where prompt == "redirect" {}
            catch OllamaFailure.message("Fixture generation error") where prompt == "error" {}
        }
        var received = false
        var pending: Task<Void, Error>?
        pending = Task { @MainActor in
            try await client.answer(model: "fixture-writer", question: "stop") { _ in
                received = true
                pending?.cancel()
            }
        }
        do { try await pending!.value; fatalError("Expected cancellation") } catch { precondition(received && pending!.isCancelled) }
        print("Discovery, streaming, incomplete stream, error, redirect, cloud rejection and cancellation passed.")
        exit(0)
    } catch { fatalError(String(describing: error)) }
}
RunLoop.main.run()
