import AppKit
import Foundation

@MainActor
final class GoogleDriveAuthService: DriveAuthProviding {
    private let configuration: GoogleDriveConfiguration
    private let tokenStore: TokenStore
    private let transport: DriveTransport
    private let redirectServerFactory: () -> LoopbackRedirectServer

    private(set) var authState: DriveAuthState?

    init(
        configuration: GoogleDriveConfiguration,
        tokenStore: TokenStore,
        transport: DriveTransport,
        redirectServerFactory: @escaping () -> LoopbackRedirectServer = { LoopbackRedirectServer() }
    ) {
        self.configuration = configuration
        self.tokenStore = tokenStore
        self.transport = transport
        self.redirectServerFactory = redirectServerFactory
        self.authState = try? tokenStore.read()
    }

    func signIn() async throws -> DriveAuthState {
        let pkce = PKCE.generate()
        let redirectServer = redirectServerFactory()
        let (redirectURI, codeTask) = try await redirectServer.start()
        defer { redirectServer.stop() }

        var components = URLComponents(url: configuration.authBaseURL, resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "client_id", value: configuration.clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: configuration.scope),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent"),
            URLQueryItem(name: "code_challenge", value: pkce.challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256")
        ]

        guard let authURL = components?.url else {
            throw SmartScanError.configurationMissing("Google OAuth URL could not be created.")
        }

        NSWorkspace.shared.open(authURL)
        let code = try await codeTask.value
        let state = try await exchangeCodeForToken(code: code, redirectURI: redirectURI, verifier: pkce.verifier)
        authState = state
        try tokenStore.write(state)
        return state
    }

    func signOut() throws {
        authState = nil
        try tokenStore.delete()
    }

    func validAccessToken() async throws -> String {
        guard let authState else {
            throw SmartScanError.driveNotAuthenticated
        }

        if !authState.isExpired {
            return authState.accessToken
        }

        let refreshed = try await refresh(using: authState.refreshToken)
        self.authState = refreshed
        try tokenStore.write(refreshed)
        return refreshed.accessToken
    }

    private func exchangeCodeForToken(code: String, redirectURI: String, verifier: String) async throws -> DriveAuthState {
        var request = URLRequest(url: configuration.tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let body = [
            "client_id": configuration.clientID,
            "code": code,
            "code_verifier": verifier,
            "grant_type": "authorization_code",
            "redirect_uri": redirectURI
        ]
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? $0.value)" }
            .joined(separator: "&")
        request.httpBody = body.data(using: .utf8)

        let (data, response) = try await transport.data(for: request)
        return try parseTokenResponse(data: data, response: response)
    }

    private func refresh(using refreshToken: String) async throws -> DriveAuthState {
        var request = URLRequest(url: configuration.tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let body = [
            "client_id": configuration.clientID,
            "grant_type": "refresh_token",
            "refresh_token": refreshToken
        ]
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? $0.value)" }
            .joined(separator: "&")
        request.httpBody = body.data(using: .utf8)

        let (data, response) = try await transport.data(for: request)
        let decoded = try parseRawTokenResponse(data: data, response: response)
        return DriveAuthState(
            accessToken: decoded.accessToken,
            refreshToken: decoded.refreshToken ?? refreshToken,
            expiry: Date().addingTimeInterval(TimeInterval(decoded.expiresIn))
        )
    }

    private func parseTokenResponse(data: Data, response: URLResponse) throws -> DriveAuthState {
        let decoded = try parseRawTokenResponse(data: data, response: response)
        guard let refreshToken = decoded.refreshToken else {
            throw SmartScanError.uploadFailed("Google Drive did not return a refresh token.")
        }

        return DriveAuthState(
            accessToken: decoded.accessToken,
            refreshToken: refreshToken,
            expiry: Date().addingTimeInterval(TimeInterval(decoded.expiresIn))
        )
    }

    private func parseRawTokenResponse(data: Data, response: URLResponse) throws -> GoogleTokenResponse {
        guard let http = response as? HTTPURLResponse, 200 ..< 300 ~= http.statusCode else {
            throw SmartScanError.uploadFailed("Google Drive authentication failed.")
        }
        return try JSONDecoder().decode(GoogleTokenResponse.self, from: data)
    }
}

private struct GoogleTokenResponse: Decodable {
    let accessToken: String
    let expiresIn: Int
    let refreshToken: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case expiresIn = "expires_in"
        case refreshToken = "refresh_token"
    }
}
