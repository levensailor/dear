#if os(macOS)
import AppKit
import Foundation
import Network
import Observation
import os
import Security
import SwiftUI

/// Dear's MCP server for AI agents (Claude Code, Cursor, Codex) on this Mac. It listens on 127.0.0.1 only, answers
/// MCP's Streamable HTTP transport with plain JSON, and requires the bearer token shown in Settings.
@MainActor
@Observable
final class AgentServer {
    static let shared = AgentServer()
    static let defaultPort = 47_833
    static let path = "/mcp"
    static let host = "127.0.0.1"
    static let maxRequestBytes = 4 << 20
    private static let log = Logger(subsystem: "com.levensailor.dear", category: "agents")
    private static let enabledKey = "agentServerEnabled"
    private static let writesKey = "agentServerAllowsEdits"
    private static let portKey = "agentServerPort"
    private static let tokenAccount = "agent-server-token"

    private(set) var status = "Off"
    private(set) var isRunning = false
    var enabled: Bool {
        didSet {
            UserDefaults.standard.set(enabled, forKey: Self.enabledKey)
            if enabled { start() } else { stop() }
        }
    }
    var allowEdits: Bool { didSet { UserDefaults.standard.set(allowEdits, forKey: Self.writesKey) } }
    let port: Int
    private(set) var token: String

    @ObservationIgnored var library: NoteLibrary?
    /// Opens the skills folder for one request; `stop` ends its sandbox access.
    @ObservationIgnored var skills: (@MainActor () -> (catalog: SkillCatalog, stop: () -> Void)?)?
    @ObservationIgnored private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.levensailor.dear.agents")

    private init() {
        let defaults = UserDefaults.standard
        enabled = defaults.bool(forKey: Self.enabledKey)
        allowEdits = defaults.bool(forKey: Self.writesKey)
        let saved = defaults.integer(forKey: Self.portKey)
        port = (1024...65535).contains(saved) ? saved : Self.defaultPort
        token = Keychain.get(Self.tokenAccount) ?? ""
    }

    var url: String { "http://\(Self.host):\(port)\(Self.path)" }

    /// For Cursor's `.cursor/mcp.json` and other clients that take a JSON server list.
    var clientConfig: String {
        let server: [String: Any] = ["url": url, "headers": ["Authorization": "Bearer \(token)"]]
        return MCPTools.json(["mcpServers": [MCPTools.serverName: server]])
    }

    var claudeCommand: String {
        "claude mcp add --transport http \(MCPTools.serverName) \(url) --header \"Authorization: Bearer \(token)\""
    }

    func startIfEnabled() { if enabled { start() } }

    func start() {
        guard listener == nil else { return }
        if token.isEmpty { resetToken() }
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(port)) else { return }
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: nwPort)
        parameters.allowLocalEndpointReuse = true
        do {
            let listener = try NWListener(using: parameters)
            let queue = self.queue
            let limit = Self.maxRequestBytes
            listener.newConnectionHandler = { @Sendable connection in
                HTTPExchange(connection: connection, queue: queue, limit: limit) { @Sendable request in
                    await AgentServer.shared.respond(to: request)
                }.start()
            }
            listener.stateUpdateHandler = { @Sendable state in
                Task { @MainActor in AgentServer.shared.update(state) }
            }
            listener.start(queue: queue)
            self.listener = listener
            status = "Starting…"
        } catch {
            status = "Couldn't start: \(error.localizedDescription)"
            Self.log.error("listener: \(error.localizedDescription, privacy: .public)")
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
        status = "Off"
    }

    /// A new token. Agents set up with the old one stop working until their config is updated.
    func resetToken() {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { return }
        token = bytes.map { String(format: "%02x", $0) }.joined()
        Keychain.set(token, for: Self.tokenAccount)
    }

    private func update(_ state: NWListener.State) {
        switch state {
        case .ready:
            isRunning = true
            status = "Listening on \(Self.host):\(port)"
            Self.log.info("listening on \(self.port)")
        case .failed(let error):
            listener?.cancel()
            listener = nil
            isRunning = false
            status = "Port \(port) is in use or blocked (\(error.localizedDescription))"
            Self.log.error("listener failed: \(error.localizedDescription, privacy: .public)")
        case .cancelled:
            isRunning = false
        default:
            break
        }
    }

    // MARK: Requests

    private static func equal(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        guard x.count == y.count else { return false }
        return zip(x, y).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
    }

    /// Browsers send Origin; a page on another site must not reach the server through DNS rebinding.
    private func allowed(origin: String?) -> Bool {
        guard let origin, !origin.isEmpty else { return true }
        return ["http://\(Self.host):\(port)", "http://localhost:\(port)"].contains(origin.lowercased())
    }

    func respond(to request: HTTPExchange.Request) -> HTTPExchange.Response {
        let path = request.path.split(separator: "?", maxSplits: 1).first.map(String.init) ?? ""
        guard path == Self.path || path == Self.path + "/" else { return .text(404, "Not Found") }
        guard allowed(origin: request.headers["origin"]) else { return .text(403, "Forbidden") }
        guard !token.isEmpty, Self.equal(request.headers["authorization"] ?? "", "Bearer \(token)") else {
            var r = HTTPExchange.Response.text(401, "Unauthorized")
            r.headers["WWW-Authenticate"] = "Bearer"
            return r
        }
        guard request.method == "POST" else {
            var r = HTTPExchange.Response.text(405, "Method Not Allowed")
            r.headers["Allow"] = "POST"
            return r
        }
        guard let library else { return .text(503, "Dear is still opening the library") }
        guard let message = try? JSONSerialization.jsonObject(with: request.body) else {
            return .json(400, MCPTools.failure(id: NSNull(), code: -32700, "Parse error"))
        }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let opened = skills?()
        defer { opened?.stop() }
        let context = MCPTools.Context(actions: NoteActions(library: library), allowWrites: allowEdits, appVersion: version,
                                       skills: opened?.catalog)
        guard let reply = MCPTools.respond(to: message, context) else { return HTTPExchange.Response(status: 202) }
        return .json(200, reply)
    }
}

/// One HTTP/1.1 request and its response on a connection, then the connection closes.
final class HTTPExchange: @unchecked Sendable {
    struct Request {
        let method: String
        let path: String
        /// Names in lowercase.
        let headers: [String: String]
        let body: Data
    }

    struct Response {
        var status: Int
        var headers: [String: String] = [:]
        var body = Data()

        static func text(_ status: Int, _ text: String) -> Response {
            Response(status: status, headers: ["Content-Type": "text/plain; charset=utf-8"], body: Data(text.utf8))
        }

        static func json(_ status: Int, _ value: Any) -> Response {
            let data = (try? JSONSerialization.data(withJSONObject: value, options: [.withoutEscapingSlashes])) ?? Data("null".utf8)
            return Response(status: status, headers: ["Content-Type": "application/json"], body: data)
        }
    }

    private static let reasons = [200: "OK", 202: "Accepted", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden",
                                  404: "Not Found", 405: "Method Not Allowed", 411: "Length Required", 413: "Payload Too Large",
                                  503: "Service Unavailable"]
    private static let headerEnd = Data("\r\n\r\n".utf8)

    private let connection: NWConnection
    private let queue: DispatchQueue
    private let limit: Int
    private let handler: @Sendable (Request) async -> Response
    private var buffer = Data()

    init(connection: NWConnection, queue: DispatchQueue, limit: Int, handler: @escaping @Sendable (Request) async -> Response) {
        self.connection = connection
        self.queue = queue
        self.limit = limit
        self.handler = handler
    }

    func start() {
        connection.stateUpdateHandler = { [connection] state in
            if case .failed = state { connection.cancel() }
        }
        connection.start(queue: queue)
        receive()
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [self] data, _, isComplete, error in
            if let data { buffer.append(data) }
            if buffer.count > limit { send(.text(413, "Payload Too Large")); return }
            switch parse() {
            case .incomplete:
                if isComplete || error != nil { connection.cancel(); return }
                receive()
            case .invalid(let response):
                send(response)
            case .ready(let request):
                Task {
                    let response = await handler(request)
                    send(response)
                }
            }
        }
    }

    private enum Parsed {
        case incomplete
        case invalid(Response)
        case ready(Request)
    }

    private func parse() -> Parsed {
        guard let end = buffer.range(of: Self.headerEnd) else { return .incomplete }
        guard let head = String(data: buffer.subdata(in: 0..<end.lowerBound), encoding: .utf8) else { return .invalid(.text(400, "Bad Request")) }
        var lines = head.components(separatedBy: "\r\n")
        let start = lines.removeFirst().split(separator: " ")
        guard start.count >= 2 else { return .invalid(.text(400, "Bad Request")) }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        if headers["transfer-encoding"]?.lowercased().contains("chunked") == true { return .invalid(.text(411, "Length Required")) }
        let length = Int(headers["content-length"] ?? "0") ?? -1
        guard length >= 0, length <= limit else { return .invalid(.text(413, "Payload Too Large")) }
        let bodyStart = end.upperBound
        guard buffer.count - bodyStart >= length else { return .incomplete }
        return .ready(Request(method: String(start[0]).uppercased(), path: String(start[1]), headers: headers,
                              body: buffer.subdata(in: bodyStart..<(bodyStart + length))))
    }

    private func send(_ response: Response) {
        var headers = response.headers
        headers["Content-Length"] = String(response.body.count)
        headers["Connection"] = "close"
        headers["Cache-Control"] = "no-store"
        var head = "HTTP/1.1 \(response.status) \(Self.reasons[response.status] ?? "Status")\r\n"
        for (name, value) in headers.sorted(by: { $0.key < $1.key }) { head += "\(name): \(value)\r\n" }
        head += "\r\n"
        var data = Data(head.utf8)
        data.append(response.body)
        connection.send(content: data, completion: .contentProcessed { [connection] _ in connection.cancel() })
    }
}

/// Settings for the MCP server.
struct AgentServerSettings: View {
    @State private var server = AgentServer.shared
    @State private var copied = ""

    var body: some View {
        @Bindable var server = server
        Toggle("MCP server: let AI agents read my notes and skills", isOn: $server.enabled)
        Toggle("Let agents edit notes", isOn: $server.allowEdits)
            .disabled(!server.enabled)
        LabeledContent("Status", value: server.status)
        if server.enabled {
            LabeledContent("Address") { Text(server.url).textSelection(.enabled).font(.caption.monospaced()) }
            HStack {
                Button("Copy Cursor config") { copy(server.clientConfig, "Copied the JSON for mcp.json.") }
                Button("Copy Claude Code command") { copy(server.claudeCommand, "Copied the claude mcp add command.") }
                Button("New Token") { server.resetToken(); copied = "Made a new token. Copy the config again for each agent." }
            }
            if !copied.isEmpty { Text(copied).font(.caption).foregroundStyle(.secondary) }
        }
        Text("The server runs only on this Mac. Agents on this Mac, such as Claude Code and Cursor, connect over MCP at 127.0.0.1 with a token that stays in your Keychain, and Dear never sends your notes or skills to an outside server. Agents can search and read notes outside the Trash, and read your skills in ~/.agents/skills through MCP's Skills extension. Dear hides passwords, keys, and codes it detects before an agent sees a note. Edits take the version the agent read, so they can't overwrite newer typing, and each one saves the old text in Version History.")
            .font(.caption).foregroundStyle(.secondary)
    }

    /// The config holds the token, so it skips clipboard history, Dear's included.
    private func copy(_ text: String, _ note: String) {
        ClipboardStore.copySecret(text)
        copied = note
    }
}
#endif
