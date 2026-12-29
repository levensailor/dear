#if os(macOS)
import AppKit
import CryptoKit
import Foundation
import Network

/// Localhost helper that finishes Google, Microsoft, and Webex sign-in and stores the refresh token as a prompt secret.
@MainActor
enum PromptOAuth {
    struct Failure: LocalizedError {
        var message: String
        var errorDescription: String? { message }
    }

    private struct Provider {
        var label: String
        var authorize: String
        var token: String
        var extra: [String: String]
    }

    private static let providers: [String: Provider] = [
        "google": Provider(label: "Google", authorize: "https://accounts.google.com/o/oauth2/v2/auth", token: "https://oauth2.googleapis.com/token", extra: ["access_type": "offline", "prompt": "consent"]),
        "microsoft": Provider(label: "Microsoft", authorize: "https://login.microsoftonline.com/{tenant}/oauth2/v2.0/authorize", token: "https://login.microsoftonline.com/{tenant}/oauth2/v2.0/token", extra: [:]),
        "webex": Provider(label: "Webex", authorize: "https://webexapis.com/v1/authorize", token: "https://webexapis.com/v1/access_token", extra: [:]),
    ]

    static func start(provider: String, noteID: UUID, store: PromptStore) async throws {
        guard let spec = providers[provider] else { throw Failure(message: "Unknown sign-in provider.") }
        let config = store.config(for: noteID)
        let clientID = PromptCatalog.string(config, "auth.\(provider).client_id")
        let secret = store.secret(noteID: noteID, path: "auth.\(provider).client_secret")
        guard !clientID.isEmpty, !secret.isEmpty else { throw Failure(message: "Save the \(spec.label) client ID and secret first.") }
        let tenant = PromptCatalog.string(config, "auth.microsoft.tenant_id").isEmpty ? "common" : PromptCatalog.string(config, "auth.microsoft.tenant_id")
        let port: UInt16 = 8765
        let redirect = "http://127.0.0.1:\(port)/oauth/\(provider)/callback"
        let verifier = random(64)
        let challenge = sha256(verifier)
        let state = random(24)
        var items = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirect),
            URLQueryItem(name: "scope", value: PromptCatalog.string(config, "auth.\(provider).scopes")),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
        ]
        for (key, value) in spec.extra { items.append(URLQueryItem(name: key, value: value)) }
        var components = URLComponents(string: spec.authorize.replacingOccurrences(of: "{tenant}", with: tenant))!
        components.queryItems = items
        let code = try await listen(port: port, expectedState: state, open: components.url!)
        let token = try await exchange(spec.token.replacingOccurrences(of: "{tenant}", with: tenant), code: code, clientID: clientID, secret: secret, redirect: redirect, verifier: verifier)
        store.saveSecret(noteID: noteID, path: "auth.\(provider).refresh_token", value: token)
    }

    private static func listen(port: UInt16, expectedState: String, open url: URL) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let listener = try! NWListener(using: .tcp, on: NWEndpoint.Port(rawValue: port)!)
            listener.newConnectionHandler = { connection in
                connection.start(queue: .main)
                connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, _, _ in
                    let text = String(data: data ?? Data(), encoding: .utf8) ?? ""
                    let query = text.split(separator: " ").dropFirst().first.map(String.init) ?? ""
                    let parts = URLComponents(string: "http://127.0.0.1\(query)")
                    let state = parts?.queryItems?.first { $0.name == "state" }?.value
                    let code = parts?.queryItems?.first { $0.name == "code" }?.value
                    let body = "Sign-in finished. You can close this window."
                    let response = "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
                    connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
                    listener.cancel()
                    if state == expectedState, let code, !code.isEmpty {
                        continuation.resume(returning: code)
                    } else {
                        continuation.resume(throwing: Failure(message: "Sign-in did not return a code."))
                    }
                }
            }
            listener.start(queue: .main)
            NSWorkspace.shared.open(url)
        }
    }

    private static func exchange(_ url: String, code: String, clientID: String, secret: String, redirect: String, verifier: String) async throws -> String {
        var request = URLRequest(url: URL(string: url)!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let fields = [
            "grant_type": "authorization_code",
            "code": code,
            "client_id": clientID,
            "client_secret": secret,
            "redirect_uri": redirect,
            "code_verifier": verifier,
        ]
        request.httpBody = fields.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? $0.value)" }.joined(separator: "&").data(using: .utf8)
        let (data, _) = try await URLSession.shared.data(for: request)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let token = json?["refresh_token"] as? String, !token.isEmpty else {
            throw Failure(message: "The provider did not return a refresh token.")
        }
        return token
    }

    private static func random(_ count: Int) -> String {
        let chars = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        return String((0..<count).map { _ in chars.randomElement()! })
    }

    private static func sha256(_ text: String) -> String {
        let digest = SHA256.hash(data: Data(text.utf8))
        return Data(digest).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}
#endif
