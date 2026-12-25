import Foundation

/// The WordPress REST API requests Dear sends and the replies it reads, kept free of UI and Keychain code so the
/// tests pin them. `shared/wordpress-fixtures.json` holds the cases. The application password only ever goes into the
/// Authorization header: no message here repeats it, the username, or anything WordPress wrote in a reply.
enum WordPressModel {
    static let keychainPrefix = "dear.wordpress."
    static let timeout: TimeInterval = 30
    static let siteRequirement = "Enter the site's https:// address, such as https://blog.example.com."
    static let applicationPasswordsHelp = URL(string: "https://make.wordpress.org/core/2020/11/05/application-passwords-integration-guide/")!

    /// The Keychain account for one site's application password. This device only, never synced.
    static func keychainAccount(_ configID: UUID) -> String { keychainPrefix + configID.uuidString }

    /// `https://host[:port][/path]` with no trailing slash, or nil. Plain http, credentials in the address, a query, or
    /// a fragment are refused. A pasted `/wp-admin` or `/wp-json` ending is dropped.
    static func normalizedSite(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.lowercased().hasPrefix("https://"), var c = URLComponents(string: text),
              c.scheme?.lowercased() == "https", let host = c.host, !host.isEmpty,
              c.user == nil, c.password == nil, c.query == nil, c.fragment == nil else { return nil }
        var path = c.path
        func trimSlashes() { while path.hasSuffix("/") { path.removeLast() } }
        trimSlashes()
        for suffix in ["/wp-admin", "/wp-json"] where path.lowercased().hasSuffix(suffix) {
            path.removeLast(suffix.count)
            trimSlashes()
        }
        c.scheme = "https"
        c.host = host.lowercased()
        c.path = path
        return c.string
    }

    static func endpoint(site: String, route: String, query: [URLQueryItem] = []) -> URL? {
        guard var c = URLComponents(string: site + "/wp-json" + route) else { return nil }
        if !query.isEmpty { c.queryItems = query }
        return c.url
    }

    /// The post's editor in wp-admin. A draft's public link only works while signed in, so this is what Dear opens.
    static func editURL(site: String, postID: String) -> URL? {
        guard let id = Int(postID) else { return nil }
        return URL(string: "\(site)/wp-admin/post.php?post=\(id)&action=edit")
    }

    /// HTTP Basic (RFC 7617) with the WordPress username and an Application Password.
    static func authorization(username: String, password: String) -> String {
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let pass = password.trimmingCharacters(in: .whitespacesAndNewlines)
        return "Basic " + Data("\(user):\(pass)".utf8).base64EncodedString()
    }

    private static func request(_ url: URL, method: String, username: String, password: String) -> URLRequest {
        var r = URLRequest(url: url)
        r.httpMethod = method
        r.timeoutInterval = timeout
        r.setValue(authorization(username: username, password: password), forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        return r
    }

    /// `GET /wp-json/wp/v2/users/me?context=edit`: answers 200 with the signed-in user.
    static func checkRequest(site: String, username: String, password: String) -> URLRequest? {
        guard let url = endpoint(site: site, route: "/wp/v2/users/me", query: [URLQueryItem(name: "context", value: "edit")]) else { return nil }
        return request(url, method: "GET", username: username, password: password)
    }

    struct PostBody: Codable, Equatable {
        var title: String
        var content: String
        /// Sent only when the post is created. An update leaves the status alone, so a post published in WordPress stays published.
        var status: String?
    }

    /// The first push creates a draft with `POST /wp/v2/posts`; later pushes update it with `POST /wp/v2/posts/<id>`.
    static func publishRequest(site: String, username: String, password: String, postID: Int?, title: String, content: String) -> URLRequest? {
        let route = postID.map { "/wp/v2/posts/\($0)" } ?? "/wp/v2/posts"
        guard let url = endpoint(site: site, route: route) else { return nil }
        var r = request(url, method: "POST", username: username, password: password)
        r.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        r.httpBody = try? JSONEncoder().encode(PostBody(title: title, content: content, status: postID == nil ? "draft" : nil))
        return r
    }

    // MARK: Replies

    struct User: Decodable, Equatable {
        var id: Int
        var name: String?
        var username: String?
        var shown: String {
            if let username, !username.isEmpty { return username }
            if let name, !name.isEmpty { return name }
            return "user \(id)"
        }
    }

    struct Post: Decodable, Equatable {
        var id: Int
        var link: String
        var modifiedGMT: String
        var status: String?
        enum CodingKeys: String, CodingKey {
            case id, link, status
            case modifiedGMT = "modified_gmt"
        }
    }

    private struct ErrorReply: Decodable { var code: String? }

    enum Call: String, Codable { case check, create, update }

    /// A fixed message for a failed call, or nil for a 2xx answer. Only WordPress's error `code` is read, never its
    /// `message`, which can quote the username.
    static func failure(_ call: Call, status: Int, body: Data) -> String? {
        if (200..<300).contains(status) { return nil }
        let code = (try? JSONDecoder().decode(ErrorReply.self, from: body))?.code ?? ""
        if code == "application_passwords_disabled" || code == "application_passwords_disabled_for_user" {
            return "Application Passwords are turned off for this WordPress site or user."
        }
        switch status {
        case 300..<400:
            return "WordPress redirected to another address. Enter the site's final https:// address."
        case 401 where code == "rest_not_logged_in":
            return "WordPress did not receive the sign-in. Some hosts remove the Authorization header; ask your host to pass it through."
        case 401:
            return "WordPress rejected the username or application password."
        case 403:
            return call == .check ? "This WordPress user can't use the REST API." : "This WordPress user can't create or edit posts."
        case 404, 410:
            return call == .update ? "The linked WordPress post no longer exists." : "No WordPress REST API was found at this address."
        case 429:
            return "WordPress is limiting requests. Try again in a minute."
        default:
            return "WordPress answered \(status)."
        }
    }
}
