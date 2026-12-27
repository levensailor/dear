import Foundation

/// The session for API calls. Dear polls several services all day, and `URLSession.shared` saves every reply to disk.
/// This one keeps replies in memory only, so a server can still answer that nothing changed.
enum APISession {
    static let shared: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache?.memoryCapacity = 8 << 20
        return URLSession(configuration: config)
    }()
}
