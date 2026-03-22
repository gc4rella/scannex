import Foundation
import Network

final class LoopbackRedirectServer {
    private var listener: NWListener?

    func start() async throws -> (redirectURI: String, codeTask: Task<String, Error>) {
        let listener = try NWListener(using: .tcp, on: .any)
        self.listener = listener

        return try await withCheckedThrowingContinuation { continuation in
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    guard let port = listener.port?.rawValue else {
                        continuation.resume(throwing: SmartScanError.configurationMissing("Could not bind a local OAuth callback port."))
                        return
                    }

                    let task = Task<String, Error> {
                        try await withCheckedThrowingContinuation { codeContinuation in
                            listener.newConnectionHandler = { connection in
                                connection.start(queue: .global())
                                connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { content, _, _, error in
                                    if let error {
                                        codeContinuation.resume(throwing: error)
                                        return
                                    }

                                    guard let content,
                                          let request = String(data: content, encoding: .utf8),
                                          let firstLine = request.split(separator: "\r\n").first,
                                          let path = firstLine.split(separator: " ").dropFirst().first,
                                          let components = URLComponents(string: "http://127.0.0.1:\(port)\(path)") else {
                                        codeContinuation.resume(throwing: SmartScanError.uploadFailed("OAuth callback could not be parsed."))
                                        return
                                    }

                                    let response = """
                                    HTTP/1.1 200 OK\r
                                    Content-Type: text/html\r
                                    \r
                                    <html><body><h1>Smart Scan</h1><p>You can close this window and return to the app.</p></body></html>
                                    """
                                    connection.send(content: response.data(using: .utf8), completion: .contentProcessed { _ in
                                        connection.cancel()
                                    })

                                    if let errorDescription = components.queryItems?.first(where: { $0.name == "error" })?.value {
                                        codeContinuation.resume(throwing: SmartScanError.uploadFailed("Google sign-in failed: \(errorDescription)"))
                                        return
                                    }

                                    guard let code = components.queryItems?.first(where: { $0.name == "code" })?.value else {
                                        codeContinuation.resume(throwing: SmartScanError.uploadFailed("OAuth callback did not contain an authorization code."))
                                        return
                                    }

                                    codeContinuation.resume(returning: code)
                                }
                            }
                        }
                    }

                    continuation.resume(returning: ("http://127.0.0.1:\(port)/oauth/callback", task))
                case let .failed(error):
                    continuation.resume(throwing: error)
                default:
                    break
                }
            }
            listener.start(queue: .global())
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }
}
