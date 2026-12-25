import CryptoKit
import Foundation
import OSLog

/// Publishes a note to a self-hosted WordPress site as a draft post, through the REST API with an Application
/// Password. The password stays in this device's Keychain under `dear.wordpress.<configID>` and only travels in the
/// Authorization header. Errors are fixed messages from WordPressModel, and the log records post IDs and HTTP
/// statuses only, so no credential, request body, or reply text reaches a log or the screen.
@MainActor
enum WordPress {
    private static let log = Logger(subsystem: "com.levensailor.dear", category: "wordpress")
    /// Notes being published right now, so a second click can't create a second post.
    private static var inFlight: Set<UUID> = []

    struct Outcome {
        var postID: Int
        var created: Bool
        var skippedImages: Int
        var editURL: URL?
    }

    static func password(for configID: UUID) -> String { Keychain.get(WordPressModel.keychainAccount(configID)) ?? "" }
    static func hasPassword(_ configID: UUID) -> Bool { !password(for: configID).isEmpty }

    static func setPassword(_ password: String, for configID: UUID) {
        let p = password.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !p.isEmpty else { return }
        Keychain.set(p, for: WordPressModel.keychainAccount(configID))
    }

    /// `GET /wp-json/wp/v2/users/me?context=edit`. Returns the user name WordPress reports.
    static func check(site raw: String, username: String, password: String) async throws -> String {
        guard let site = WordPressModel.normalizedSite(raw) else { throw IntegrationError(WordPressModel.siteRequirement) }
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let pass = password.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !user.isEmpty, !pass.isEmpty else { throw IntegrationError("Enter the WordPress username and an application password.") }
        guard let request = WordPressModel.checkRequest(site: site, username: user, password: pass) else { throw IntegrationError(WordPressModel.siteRequirement) }
        let (data, status) = try await send(request)
        if let message = WordPressModel.failure(.check, status: status, body: data) {
            log.error("WordPress connection check failed with HTTP \(status, privacy: .public)")
            throw IntegrationError(message)
        }
        guard let me = try? JSONDecoder().decode(WordPressModel.User.self, from: data) else { throw IntegrationError("Unexpected reply from WordPress.") }
        return me.shown
    }

    /// The first push creates a draft; later pushes update the same post. The link is saved on this device.
    static func publish(noteID: UUID, config c: IntegrationConfig, notes: NoteStore, integrations: IntegrationStore) async throws -> Outcome {
        guard let note = notes.note(noteID) else { throw IntegrationError("This note is no longer in Dear.") }
        guard let site = WordPressModel.normalizedSite(c.site) else { throw IntegrationError(WordPressModel.siteRequirement) }
        let pass = password(for: c.id)
        guard !pass.isEmpty else { throw IntegrationError("Add the application password on this Mac: choose \(c.name) under Integrations.") }
        guard !inFlight.contains(noteID) else { throw IntegrationError("This note is already being published.") }
        inFlight.insert(noteID)
        defer { inFlight.remove(noteID) }

        notes.flush(noteID)
        let converted = BlockMarkup.convert(FrontMatter.titleParts(notes.currentBody(noteID)).rest)
        let existing = integrations.post(noteID, site: c.id)
        let postID = existing.flatMap { Int($0.externalID) }
        guard let request = WordPressModel.publishRequest(site: site, username: c.username, password: pass, postID: postID,
                                                          title: note.title, content: converted.markup) else {
            throw IntegrationError(WordPressModel.siteRequirement)
        }
        let (data, status) = try await send(request)
        if let message = WordPressModel.failure(postID == nil ? .create : .update, status: status, body: data) {
            log.error("WordPress publish failed with HTTP \(status, privacy: .public)")
            throw IntegrationError(message)
        }
        guard let post = try? JSONDecoder().decode(WordPressModel.Post.self, from: data) else { throw IntegrationError("Unexpected reply from WordPress.") }
        let now = Date()
        integrations.setPost(noteID, site: c.id, ExternalLink(integration: c.id, externalID: String(post.id), target: post.link,
                                                               baseHash: hash(converted.markup), created: existing?.created ?? now,
                                                               updated: now, modifiedGMT: post.modifiedGMT))
        log.info("Saved a note to WordPress post \(post.id, privacy: .public), \(converted.skippedImages, privacy: .public) images left out")
        return Outcome(postID: post.id, created: postID == nil, skippedImages: converted.skippedImages,
                       editURL: WordPressModel.editURL(site: site, postID: String(post.id)))
    }

    /// Redirects are not followed, so the Authorization header never goes to an address the user didn't enter.
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static func send(_ request: URLRequest) async throws -> (Data, Int) {
        do {
            let (data, response) = try await URLSession.shared.data(for: request, delegate: NoRedirects())
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch {
            throw IntegrationError("WordPress did not respond.")
        }
    }

    private static func hash(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
