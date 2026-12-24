import Foundation

extension Raindrop {
    struct APIError: LocalizedError, Equatable {
        let message: String
        var status = 0
        var errorDescription: String? { message }
    }

    struct Response {
        var status: Int
        var headers: [String: String]
        var body: Data

        func header(_ name: String) -> String? {
            headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
        }
    }

    typealias Transport = @Sendable (URLRequest) async throws -> Response

    static let urlSession: Transport = { request in
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError(message: "Unexpected reply from Raindrop.") }
        var headers: [String: String] = [:]
        for (key, value) in http.allHeaderFields {
            if let key = key as? String { headers[key] = "\(value)" }
        }
        return Response(status: http.statusCode, headers: headers, body: data)
    }

    /// One Raindrop account. Each sync makes a client; `shared` keeps the rate-limit window across them.
    @MainActor
    final class Client {
        static var sharedLimiter = Limiter()
        private let usesShared: Bool
        private let token: String
        private let transport: Transport
        private let sleep: @Sendable (Double) async -> Void
        private let now: @Sendable () -> Double
        private var ownLimiter: Limiter
        private(set) var requests = 0
        var limiter: Limiter {
            get { usesShared ? Client.sharedLimiter : ownLimiter }
            set { if usesShared { Client.sharedLimiter = newValue } else { ownLimiter = newValue } }
        }

        /// Pass a `limiter` to keep this client's window to itself, as the tests do.
        init(token: String, transport: @escaping Transport = Raindrop.urlSession,
             sleep: @escaping @Sendable (Double) async -> Void = { ms in try? await Task.sleep(nanoseconds: UInt64(max(0, ms)) * 1_000_000) },
             now: @escaping @Sendable () -> Double = { Date().timeIntervalSince1970 * 1000 }, limiter: Limiter? = nil) {
            self.token = token
            self.transport = transport
            self.sleep = sleep
            self.now = now
            self.usesShared = limiter == nil
            self.ownLimiter = limiter ?? Limiter()
        }

        func request(_ method: String, _ path: String, body: [String: Any]? = nil) async throws -> [String: Any] {
            var attempt = 0
            while true {
                let wait = limiter.wait(now: now())
                if wait > 0 { await sleep(wait) }
                let sentAt = now()
                limiter.sent = limiter.sent.filter { sentAt - $0 < 60_000 } + [sentAt]
                requests += 1
                guard let url = URL(string: Raindrop.api + path) else { throw APIError(message: "Raindrop address is invalid.") }
                var request = URLRequest(url: url)
                request.httpMethod = method
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                request.setValue("application/json", forHTTPHeaderField: "Accept")
                if let body {
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.httpBody = try JSONSerialization.data(withJSONObject: body)
                }
                let response: Response
                do { response = try await transport(request) }
                catch { throw APIError(message: "Raindrop did not respond.") }
                let header: (String) -> String? = { response.header($0) }
                limiter.record(header, now: now())
                if let delay = Raindrop.retryDelay(status: response.status, header: header, attempt: attempt, now: now()) {
                    if response.status == 429 { limiter.remaining = 0 }
                    await sleep(delay)
                    attempt += 1
                    continue
                }
                switch response.status {
                case 401, 403: throw APIError(message: "Raindrop rejected the token.", status: response.status)
                case 429: throw APIError(message: "Raindrop is limiting requests. Dear will try again.", status: 429)
                case 404: throw APIError(message: "Raindrop could not find that item.", status: 404)
                case 200...299: break
                default: throw APIError(message: "Raindrop returned \(response.status).", status: response.status)
                }
                guard let row = (try? JSONSerialization.jsonObject(with: response.body)) as? [String: Any] else {
                    throw APIError(message: "Unexpected reply from Raindrop.", status: response.status)
                }
                if (row["result"] as? Bool) == false {
                    throw APIError(message: (row["errorMessage"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Raindrop refused the change.", status: response.status)
                }
                return row
            }
        }

        func user() async throws -> String {
            let user = try await request("GET", "/user")["user"] as? [String: Any]
            if let name = user?["fullName"] as? String, !name.isEmpty { return name }
            if let id = user?["_id"] as? NSNumber { return "user \(id)" }
            throw APIError(message: "Unexpected reply from Raindrop.")
        }

        func stats() async throws -> String {
            Raindrop.statsSignature(try await request("GET", "/user/stats"))
        }

        func collections() async throws -> [Folder] {
            let roots = try await request("GET", "/collections")["items"] as? [Any] ?? []
            let children = try await request("GET", "/collections/childrens")["items"] as? [Any] ?? []
            var seen = Set<Int>()
            return (roots + children).compactMap { raw in
                guard let c = Raindrop.collection(raw), c.id > 0, !seen.contains(c.id) else { return nil }
                seen.insert(c.id)
                return c
            }
        }

        func page(_ collection: Int, _ page: Int) async throws -> [Item] {
            let items = try await request("GET", "/raindrops/\(collection)?perpage=\(Raindrop.perPage)&page=\(page)&sort=created")["items"] as? [Any] ?? []
            return items.compactMap { Raindrop.item($0) }
        }

        /// Every page of a collection. `0` is everything except Trash.
        func all(_ collection: Int, maxPages: Int = 400, stop: (([Item]) -> Bool)? = nil) async throws -> [Item] {
            var found: [Int: Item] = [:]
            var order: [Int] = []
            for number in 0..<maxPages {
                let items = try await page(collection, number)
                for item in items {
                    if found[item.id] == nil { order.append(item.id) }
                    found[item.id] = item
                }
                if items.count < Raindrop.perPage || stop?(order.compactMap { found[$0] }) == true { break }
            }
            return order.compactMap { found[$0] }
        }

        func item(_ id: Int) async throws -> Item? {
            do { return Raindrop.item(try await request("GET", "/raindrop/\(id)")["item"]) }
            catch let error as APIError where error.status == 404 { return nil }
        }

        private func payload(_ fields: Fields, collection: Int) -> [String: Any] {
            let clean = Raindrop.normalize(fields)
            return ["link": clean.url, "title": clean.title, "excerpt": clean.excerpt, "note": clean.note, "tags": clean.tags, "collection": ["$id": collection]]
        }

        static let batchLimit = 100

        func create(_ fields: Fields, collection: Int) async throws -> Int {
            let reply = try await request("POST", "/raindrop", body: payload(fields, collection: collection))
            guard let id = ((reply["item"] as? [String: Any])?["_id"] as? NSNumber)?.intValue else { throw APIError(message: "Raindrop did not return a bookmark id.") }
            return id
        }

        /// Batch-creates raindrops (at most 100 per request), throttled through the shared rate limiter.
        func createBatch(_ items: [(fields: Fields, collection: Int)]) async throws -> [Int] {
            guard !items.isEmpty else { return [] }
            var created: [Int] = []
            var start = 0
            while start < items.count {
                let end = min(start + Self.batchLimit, items.count)
                let slice = items[start..<end]
                let body: [String: Any] = ["items": slice.map { payload($0.fields, collection: $0.collection) }]
                let reply = try await request("POST", "/raindrops", body: body)
                guard let rows = reply["items"] as? [[String: Any]], rows.count == slice.count else {
                    throw APIError(message: "Raindrop did not return the created bookmarks.")
                }
                for row in rows {
                    guard let id = (row["_id"] as? NSNumber)?.intValue else {
                        throw APIError(message: "Raindrop did not return a bookmark id.")
                    }
                    created.append(id)
                }
                start = end
            }
            return created
        }

        func update(_ id: Int, fields: Fields?, collection: Int) async throws {
            _ = try await request("PUT", "/raindrop/\(id)", body: fields.map { payload($0, collection: collection) } ?? ["collection": ["$id": collection]])
        }

        /// Moves a raindrop to Raindrop's Trash. One already there is left alone, because deleting it again is permanent.
        func moveToTrash(_ id: Int) async throws {
            guard let current = try await item(id), current.collection != Raindrop.trash else { return }
            _ = try await request("DELETE", "/raindrop/\(id)")
        }

        func createCollection(_ title: String, parent: Int?) async throws -> Int {
            var body: [String: Any] = ["title": title]
            if let parent { body["parent"] = ["$id": parent] }
            let reply = try await request("POST", "/collection", body: body)
            guard let id = ((reply["item"] as? [String: Any])?["_id"] as? NSNumber)?.intValue else { throw APIError(message: "Raindrop did not return a collection id.") }
            return id
        }

        func updateCollection(_ id: Int, title: String, parent: Int?) async throws {
            var body: [String: Any] = ["title": title]
            if let parent { body["parent"] = ["$id": parent] }
            _ = try await request("PUT", "/collection/\(id)", body: body)
        }

        /// Removes a collection. Its raindrops go to Raindrop's Trash.
        func removeCollection(_ id: Int) async throws {
            guard id > 0 else { return }
            _ = try await request("DELETE", "/collection/\(id)")
        }

        func existing(_ url: String) async throws -> [Int] {
            let reply = try await request("POST", "/import/url/exists", body: ["urls": [url]])
            return (reply["ids"] as? [Any] ?? []).compactMap { ($0 as? NSNumber)?.intValue }
        }
    }
}
