import AuthenticationServices
import Combine
import CryptoKit
import Foundation

/// Handles Gmail OAuth 2.0 using ASWebAuthenticationSession (no external SDK).
/// Only requests the read-only Gmail scope. Tokens never leave the device.
@MainActor
final class GoogleAuthManager: NSObject, ObservableObject {

    static let shared = GoogleAuthManager()

    // MARK: - Configuration
    // Credentials are loaded from Secrets.plist (not committed to git).
    // See ExpenseTracker/Config/Secrets.plist.example for setup instructions.
    private enum Config {
        static var clientID: String       { AppSecrets.googleClientID }
        static var redirectURI: String    { AppSecrets.googleRedirectURI }
        static let scope         = "https://www.googleapis.com/auth/gmail.readonly"
        static let authEndpoint  = "https://accounts.google.com/o/oauth2/v2/auth"
        static let tokenEndpoint = "https://oauth2.googleapis.com/token"
        static let revokeEndpoint = "https://oauth2.googleapis.com/revoke"
    }

    // MARK: - Published State

    @Published private(set) var isAuthenticated = false
    @Published private(set) var userEmail: String?
    @Published private(set) var error: AuthError?

    private var webAuthSession: ASWebAuthenticationSession?

    // Ephemeral per-flow PKCE state — kept in memory only, cleared after each attempt
    private var pendingState: String?
    private var pendingCodeVerifier: String?

    override init() {
        super.init()
        restoreSession()
    }

    // MARK: - Public API

    /// Starts the OAuth flow. Opens Safari-based consent screen.
    func signIn(presentationAnchor: ASPresentationAnchor) async {
        // Generate fresh PKCE pair and CSRF state for this flow
        let codeVerifier = generateCodeVerifier()
        let challenge    = codeChallenge(for: codeVerifier)
        let state        = UUID().uuidString

        pendingCodeVerifier = codeVerifier
        pendingState        = state

        guard let url = buildAuthURL(state: state, codeChallenge: challenge) else {
            error = .invalidConfiguration
            clearPendingFlowState()
            return
        }

        do {
            let callbackURL = try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<URL, Error>) in
                let session = ASWebAuthenticationSession(
                    url: url,
                    callbackURLScheme: callbackScheme()
                ) { callbackURL, sessionError in
                    if let sessionError {
                        continuation.resume(throwing: sessionError)
                    } else if let callbackURL {
                        continuation.resume(returning: callbackURL)
                    } else {
                        continuation.resume(throwing: AuthError.noCallback)
                    }
                }
                session.presentationContextProvider = self
                session.prefersEphemeralWebBrowserSession = true   // no cookie sharing
                self.webAuthSession = session
                session.start()
            }

            try await exchangeCodeForTokens(from: callbackURL)
            await fetchAndStoreUserEmail()
            isAuthenticated = true
            userEmail = KeychainManager.shared.loadOptional(for: .userEmail)

        } catch let authError as AuthError {
            error = authError
        } catch {
            self.error = .unknown(error.localizedDescription)
        }

        clearPendingFlowState()
    }

    /// Revokes tokens with Google, then clears all local credentials.
    func signOut() async {
        await revokeTokens()
        KeychainManager.shared.deleteAll()
        isAuthenticated = false
        userEmail = nil
    }

    /// Revokes all tokens at Google's revocation endpoint.
    /// Call this on detected device compromise or when tokens may be stolen.
    func revokeTokens() async {
        // Prefer revoking the refresh token (revokes all associated access tokens too)
        let token = KeychainManager.shared.loadOptional(for: .refreshToken)
                 ?? KeychainManager.shared.loadOptional(for: .accessToken)
        guard let token else { return }

        guard var components = URLComponents(string: Config.revokeEndpoint) else { return }
        components.queryItems = [URLQueryItem(name: "token", value: token)]
        guard let url = components.url else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        _ = try? await URLSession.shared.data(for: request)
    }

    /// Returns a valid access token, refreshing if expired.
    func validAccessToken() async throws -> String {
        let token = try KeychainManager.shared.load(for: .accessToken)

        if let expiryString = KeychainManager.shared.loadOptional(for: .tokenExpiry),
           let expiry = ISO8601DateFormatter().date(from: expiryString),
           expiry > Date().addingTimeInterval(60) {
            return token
        }

        return try await refreshAccessToken()
    }

    // MARK: - Private: Build Auth URL

    private func buildAuthURL(state: String, codeChallenge: String) -> URL? {
        var components = URLComponents(string: Config.authEndpoint)
        components?.queryItems = [
            URLQueryItem(name: "client_id",             value: Config.clientID),
            URLQueryItem(name: "redirect_uri",          value: Config.redirectURI),
            URLQueryItem(name: "response_type",         value: "code"),
            URLQueryItem(name: "scope",                 value: Config.scope),
            URLQueryItem(name: "access_type",           value: "offline"),
            URLQueryItem(name: "prompt",                value: "consent"),
            URLQueryItem(name: "state",                 value: state),
            URLQueryItem(name: "code_challenge",        value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256")
        ]
        return components?.url
    }

    private func callbackScheme() -> String {
        String(Config.redirectURI.split(separator: ":").first ?? "")
    }

    // MARK: - Private: Code Exchange

    private func exchangeCodeForTokens(from callbackURL: URL) async throws {
        guard let expectedComponents = URLComponents(string: Config.redirectURI),
              let actualComponents   = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false) else {
            throw AuthError.invalidCallbackURL
        }

        // 1. Verify the callback URL scheme and host exactly match the registered redirect URI
        guard actualComponents.scheme == expectedComponents.scheme,
              actualComponents.host   == expectedComponents.host else {
            throw AuthError.invalidCallbackURL
        }

        // 2. Verify the state parameter to prevent CSRF
        let returnedState = actualComponents.queryItems?.first(where: { $0.name == "state" })?.value
        guard returnedState == pendingState, pendingState != nil else {
            throw AuthError.stateMismatch
        }

        // 3. Extract authorization code
        guard let code = actualComponents.queryItems?.first(where: { $0.name == "code" })?.value else {
            throw AuthError.noAuthorizationCode
        }

        // 4. Require the PKCE verifier — must exist from the same flow that built the auth URL
        guard let codeVerifier = pendingCodeVerifier else {
            throw AuthError.invalidConfiguration
        }

        var request = URLRequest(url: URL(string: Config.tokenEndpoint)!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let body: [String: String] = [
            "code":          code,
            "client_id":     Config.clientID,
            "redirect_uri":  Config.redirectURI,
            "grant_type":    "authorization_code",
            "code_verifier": codeVerifier          // PKCE: proves this client generated the challenge
        ]
        request.httpBody = formEncoded(body).data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        try validateHTTPResponse(response)
        try saveTokens(from: data)
    }

    // MARK: - Private: Token Refresh

    @discardableResult
    func refreshAccessToken() async throws -> String {
        guard let refreshToken = KeychainManager.shared.loadOptional(for: .refreshToken) else {
            await signOut()
            throw AuthError.notAuthenticated
        }

        var request = URLRequest(url: URL(string: Config.tokenEndpoint)!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let body: [String: String] = [
            "refresh_token": refreshToken,
            "client_id":     Config.clientID,
            "grant_type":    "refresh_token"
        ]
        request.httpBody = formEncoded(body).data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        try validateHTTPResponse(response)
        return try saveTokens(from: data)
    }

    // MARK: - Private: Token Persistence

    @discardableResult
    private func saveTokens(from data: Data) throws -> String {
        struct TokenResponse: Decodable {
            let access_token: String
            let expires_in: Int
            let refresh_token: String?
            let token_type: String
        }

        let tokenResponse = try JSONDecoder().decode(TokenResponse.self, from: data)
        let expiry = Date().addingTimeInterval(TimeInterval(tokenResponse.expires_in))

        try KeychainManager.shared.save(tokenResponse.access_token, for: .accessToken)
        try KeychainManager.shared.save(
            ISO8601DateFormatter().string(from: expiry), for: .tokenExpiry
        )

        if let refreshToken = tokenResponse.refresh_token {
            try KeychainManager.shared.save(refreshToken, for: .refreshToken)
        }

        return tokenResponse.access_token
    }

    private func restoreSession() {
        if KeychainManager.shared.loadOptional(for: .accessToken) != nil {
            isAuthenticated = true
            userEmail = KeychainManager.shared.loadOptional(for: .userEmail)
        }
    }

    // MARK: - Fetch User Email

    private func fetchAndStoreUserEmail() async {
        guard let token = KeychainManager.shared.loadOptional(for: .accessToken) else { return }
        var request = URLRequest(url: URL(string: "https://www.googleapis.com/oauth2/v2/userinfo")!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            struct UserInfo: Decodable { let email: String? }
            if let email = try JSONDecoder().decode(UserInfo.self, from: data).email {
                try KeychainManager.shared.save(email, for: .userEmail)
            }
        } catch {
            print("[Auth] Could not fetch user email: \(error.localizedDescription)")
        }
    }

    // MARK: - PKCE Helpers

    /// Generates a cryptographically random PKCE code verifier (RFC 7636 §4.1).
    private func generateCodeVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64URLEncodedString()
    }

    /// Computes the S256 code challenge from a verifier (RFC 7636 §4.2).
    private func codeChallenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest).base64URLEncodedString()
    }

    private func clearPendingFlowState() {
        pendingState        = nil
        pendingCodeVerifier = nil
    }

    // MARK: - Other Helpers

    private func formEncoded(_ params: [String: String]) -> String {
        params.map { k, v in
            let ek = k.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? k
            let ev = v.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? v
            return "\(ek)=\(ev)"
        }.joined(separator: "&")
    }

    private func validateHTTPResponse(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else {
            throw AuthError.tokenExchangeFailed
        }
    }
}

// MARK: - ASWebAuthenticationPresentationContextProviding

extension GoogleAuthManager: ASWebAuthenticationPresentationContextProviding {
    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let windowScenes = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
            let keyWindow = windowScenes
                .flatMap { $0.windows }
                .first { $0.isKeyWindow }
            return keyWindow ?? ASPresentationAnchor(windowScene: windowScenes.first!)
        }
    }
}

// MARK: - Errors

enum AuthError: LocalizedError {
    case invalidConfiguration
    case noCallback
    case noAuthorizationCode
    case invalidCallbackURL
    case stateMismatch
    case tokenExchangeFailed
    case notAuthenticated
    case unknown(String)

    var errorDescription: String? {
        switch self {
        case .invalidConfiguration:  return "OAuth configuration is incomplete. Check client ID."
        case .noCallback:            return "OAuth callback was not received."
        case .noAuthorizationCode:   return "Authorization code missing from callback URL."
        case .invalidCallbackURL:    return "Callback URL does not match the registered redirect URI."
        case .stateMismatch:         return "OAuth state mismatch — possible CSRF attack detected."
        case .tokenExchangeFailed:   return "Token exchange with Google failed."
        case .notAuthenticated:      return "User is not authenticated. Please sign in again."
        case .unknown(let msg):      return "Authentication error: \(msg)"
        }
    }
}

// MARK: - Data + Base64URL

private extension Data {
    /// RFC 4648 §5 Base64URL encoding without padding.
    func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
