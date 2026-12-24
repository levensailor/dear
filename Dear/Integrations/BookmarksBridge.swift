import Foundation
import Darwin
#if os(macOS)
import AppKit
#endif

/// Listens for the Chrome extension's native-messaging host and installs that host on the Mac.
final class BookmarksBridge: @unchecked Sendable {
    static let shared = BookmarksBridge()
    static let extensionID = "aokndmcookanboiiklabmamfancgakoh"
    static let hostName = "com.levensailor.dear.bookmarks"

    private let lock = NSLock()
    private var listenFD: Int32 = -1
    private var clientFD: Int32 = -1
    private var starting = false
    private var waiter: ((Result<[String: Any], Error>) -> Void)?
    private var waiterID = 0
    private var onChanged: (@MainActor () -> Void)?
    private var onClip: (@MainActor (WebClip.Request) -> WebClip.Response)?

    private init() {}

    static var realHome: String {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir { return String(cString: dir) }
        return NSHomeDirectory()
    }

    static var socketPath: String { realHome + "/Library/Application Support/Dear/bookmarks.sock" }

    var connected: Bool {
        lock.lock()
        defer { lock.unlock() }
        return clientFD >= 0
    }

    func start() {
        lock.lock()
        if listenFD >= 0 || starting { lock.unlock(); return }
        starting = true
        lock.unlock()
        Thread.detachNewThread { [weak self] in self?.serve() }
    }

    func setHandler(_ handler: @escaping @MainActor () -> Void) {
        lock.lock()
        onChanged = handler
        lock.unlock()
    }

    func setClipHandler(_ handler: @escaping @MainActor (WebClip.Request) -> WebClip.Response) {
        lock.lock()
        onClip = handler
        lock.unlock()
    }

    private func send(_ object: [String: Any]) {
        guard var line = try? JSONSerialization.data(withJSONObject: object) else { return }
        line.append(10)
        lock.lock()
        let fd = clientFD
        lock.unlock()
        guard fd >= 0 else { return }
        _ = line.withUnsafeBytes { raw in write(fd, raw.baseAddress, line.count) }
    }

    func roundTrip(_ object: [String: Any]) async throws -> [String: Any] {
        let body = try JSONSerialization.data(withJSONObject: object)
        var line = body
        line.append(10)
        return try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            guard clientFD >= 0 else {
                lock.unlock()
                continuation.resume(throwing: IntegrationError("Install the Dear Bookmarks extension and open Chrome."))
                return
            }
            waiterID += 1
            let id = waiterID
            let fd = clientFD
            waiter = { continuation.resume(with: $0) }
            lock.unlock()
            let wrote = line.withUnsafeBytes { raw in write(fd, raw.baseAddress, line.count) }
            guard wrote == line.count else {
                finish(id, .failure(IntegrationError("The Chrome extension disconnected.")))
                return
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 8) { [weak self] in
                self?.finish(id, .failure(IntegrationError("Chrome did not answer.")))
            }
        }
    }

    private func serve() {
        do {
            let fd = try bindSocket()
            lock.lock()
            listenFD = fd
            lock.unlock()
            while true {
                let client = accept(fd, nil, nil)
                if client < 0 { break }
                take(client)
            }
        } catch {
            lock.lock()
            listenFD = -1
            lock.unlock()
        }
    }

    private func bindSocket() throws -> Int32 {
        try BookmarksAccess.withGrant {
            let path = Self.socketPath
            try FileManager.default.createDirectory(at: URL(fileURLWithPath: path).deletingLastPathComponent(), withIntermediateDirectories: true)
            return try openSocket(at: path)
        }
    }

    private func openSocket(at path: String) throws -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw IntegrationError("Could not open the bookmark connection.") }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8CString)
        guard bytes.count <= MemoryLayout.size(ofValue: addr.sun_path) else {
            close(fd)
            throw IntegrationError("The bookmark connection path is too long.")
        }
        withUnsafeMutablePointer(to: &addr.sun_path.0) { dest in
            bytes.withUnsafeBufferPointer { src in
                guard let source = src.baseAddress else { return }
                _ = memcpy(UnsafeMutableRawPointer(dest), source, bytes.count)
            }
        }
        unlink(path)
        let size = socklen_t(MemoryLayout<sockaddr_un>.size)
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, size) }
        }
        guard bound == 0 else {
            close(fd)
            throw IntegrationError("Could not listen for the Chrome extension. \(String(cString: strerror(errno)))")
        }
        chmod(path, 0o600)
        guard listen(fd, 1) == 0 else {
            close(fd)
            throw IntegrationError("Could not listen for the Chrome extension.")
        }
        return fd
    }

    private func take(_ client: Int32) {
        lock.lock()
        if clientFD >= 0 { close(clientFD) }
        clientFD = client
        lock.unlock()
        Thread.detachNewThread { [weak self] in self?.readLoop(client) }
    }

    private func readLoop(_ client: Int32) {
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 8192)
        while true {
            let count = chunk.withUnsafeMutableBytes { read(client, $0.baseAddress, $0.count) }
            if count <= 0 { break }
            buffer.append(contentsOf: chunk[0..<count])
            while let newline = buffer.firstIndex(of: 10) {
                let line = Data(buffer.prefix(upTo: newline))
                buffer.removeSubrange(...newline)
                deliver(line)
            }
        }
        lock.lock()
        if clientFD == client { clientFD = -1 }
        lock.unlock()
        close(client)
        finish(waiterID, .failure(IntegrationError("The Chrome extension disconnected.")))
    }

    private func deliver(_ line: Data) {
        guard !line.isEmpty, let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return }
        let type = object["type"] as? String ?? ""
        if type == "changed" || type == "hello" {
            let handler = onChanged
            DispatchQueue.main.async { handler?() }
            return
        }
        if type == "clip" {
            handleClip(object)
            return
        }
        finish(waiterID, .success(object))
    }

    private func handleClip(_ object: [String: Any]) {
        guard let request = WebClip.Request.parse(object) else {
            let id = object["id"] as? String ?? ""
            send(WebClip.Response.failure(id: id, error: "Invalid clip request.").jsonObject)
            return
        }
        lock.lock()
        let handler = onClip
        lock.unlock()
        guard let handler else {
            send(WebClip.Response.failure(id: request.id, error: "Dear is not ready to save clips.").jsonObject)
            return
        }
        Task { @MainActor [weak self] in
            let response = handler(request)
            self?.send(response.jsonObject)
        }
    }

    private func finish(_ id: Int, _ result: Result<[String: Any], Error>) {
        lock.lock()
        guard id == waiterID, let waiter else { lock.unlock(); return }
        waiterID += 1
        self.waiter = nil
        lock.unlock()
        waiter(result)
    }
}

enum BookmarksInstall {
    /// Copies the extension and registers the native host. Returns the folder Chrome should load.
    static func install() throws -> String {
        let home = BookmarksBridge.realHome
        let support = URL(fileURLWithPath: home + "/Library/Application Support/Dear", isDirectory: true)
        let extensionDir = support.appendingPathComponent("ChromeExtension", isDirectory: true)
        let hostDest = support.appendingPathComponent("dear-bookmarks-host.pl")
        guard let script = Bundle.main.url(forResource: "dear-bookmarks-host", withExtension: "pl"),
              let bundled = Bundle.main.url(forResource: "dear-bookmarks", withExtension: nil) else {
            throw IntegrationError("The bookmark extension is not in this build of Dear.")
        }
        let fm = FileManager.default
        do {
            try BookmarksAccess.withGrant {
                try fm.createDirectory(at: support, withIntermediateDirectories: true)
                if fm.fileExists(atPath: extensionDir.path) { try fm.removeItem(at: extensionDir) }
                try fm.copyItem(at: bundled, to: extensionDir)
                if fm.fileExists(atPath: hostDest.path) { try fm.removeItem(at: hostDest) }
                try fm.copyItem(at: script, to: hostDest)
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hostDest.path)
                let manifest: [String: Any] = [
                    "name": BookmarksBridge.hostName,
                    "description": "Dear Chrome bookmarks",
                    "path": hostDest.path,
                    "type": "stdio",
                    "allowed_origins": ["chrome-extension://\(BookmarksBridge.extensionID)/"],
                ]
                let data = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted])
                let hosts = URL(fileURLWithPath: home + "/Library/Application Support/Google/Chrome/NativeMessagingHosts", isDirectory: true)
                try fm.createDirectory(at: hosts, withIntermediateDirectories: true)
                try data.write(to: hosts.appendingPathComponent("\(BookmarksBridge.hostName).json"), options: .atomic)
            }
        } catch let error as BookmarksAccess.AccessError {
            throw error
        } catch let error as IntegrationError {
            throw error
        } catch {
            if BookmarksAccess.isPermission(error) { throw BookmarksAccess.AccessError() }
            throw IntegrationError("Dear could not install the Chrome connection. \(error.localizedDescription)")
        }
        BookmarksBridge.shared.start()
        return (extensionDir.path as NSString).abbreviatingWithTildeInPath
    }

    #if os(macOS)
    /// Asks macOS to grant Application Support, then installs the host.
    @MainActor
    static func connect() async throws -> String {
        if !BookmarksAccess.usable() {
            guard BookmarksAccess.request() else { throw BookmarksAccess.AccessError() }
        }
        do { return try install() }
        catch is BookmarksAccess.AccessError {
            BookmarksAccess.clear()
            guard BookmarksAccess.request() else { throw BookmarksAccess.AccessError() }
            return try install()
        }
    }
    #endif
}

/// Permission for the real Application Support folder. The sandbox can block creating it until the user allows that folder.
enum BookmarksAccess {
    static let defaultsKey = "dear.bookmarks.applicationSupport"

    struct AccessError: LocalizedError {
        var errorDescription: String? { "Dear needs permission to save the Chrome connection in Application Support." }
    }

    static var supportURL: URL {
        URL(fileURLWithPath: BookmarksBridge.realHome + "/Library/Application Support", isDirectory: true)
    }

    @discardableResult
    static func save(_ url: URL) -> Bool {
        #if os(macOS)
        guard let data = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) else { return false }
        UserDefaults.standard.set(data, forKey: defaultsKey)
        return true
        #else
        return false
        #endif
    }

    /// The saved folder is Application Support and macOS still starts its security scope.
    static func usable() -> Bool {
        guard let url = resolved(), grantsChromeAccess(url) else { return false }
        let started = url.startAccessingSecurityScopedResource()
        if started { url.stopAccessingSecurityScopedResource() }
        return started
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: defaultsKey)
    }

    #if os(macOS)
    /// The system open panel. A click on Library does not grant Application Support.
    @MainActor
    static func request() -> Bool {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.showsHiddenFiles = true
        panel.prompt = "Open"
        panel.title = "Open Application Support"
        panel.message = "macOS is asking which folder Dear may use. Select Application Support, then click Open."
        panel.directoryURL = supportURL.deletingLastPathComponent()
        let delegate = BookmarksPanelDelegate()
        panel.delegate = delegate
        NSApp.activate(ignoringOtherApps: true)
        let response = panel.runModal()
        guard response == .OK, let url = panel.url, grantsChromeAccess(url) else { return false }
        guard url.startAccessingSecurityScopedResource() else { return false }
        defer { url.stopAccessingSecurityScopedResource() }
        guard save(url), usable() else { clear(); return false }
        return true
    }
    #endif

    static func withGrant<T>(_ body: () throws -> T) throws -> T {
        let url = resolved()
        let started = url?.startAccessingSecurityScopedResource() ?? false
        defer { if started, let url { url.stopAccessingSecurityScopedResource() } }
        return try body()
    }

    /// Only the Application Support folder. A grant for Library does not include it.
    static func grantsChromeAccess(_ url: URL) -> Bool {
        let chosen = url.resolvingSymlinksInPath().standardizedFileURL.path
        let support = supportURL.resolvingSymlinksInPath().standardizedFileURL.path
        return chosen.caseInsensitiveCompare(support) == .orderedSame
    }

    /// Application Support itself, or a parent folder whose access includes it.
    static func accepts(_ url: URL) -> Bool {
        let chosen = url.resolvingSymlinksInPath().standardizedFileURL.path
        let support = supportURL.resolvingSymlinksInPath().standardizedFileURL.path
        if chosen.caseInsensitiveCompare(support) == .orderedSame { return true }
        let parent = chosen.hasSuffix("/") ? chosen : chosen + "/"
        return support.range(of: parent, options: [.anchored, .caseInsensitive]) != nil
    }

    static func isPermission(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain && [NSFileReadNoPermissionError, NSFileWriteNoPermissionError].contains(ns.code) { return true }
        if ns.domain == NSPOSIXErrorDomain && (ns.code == Int(EACCES) || ns.code == Int(EPERM)) { return true }
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? Error, isPermission(underlying) { return true }
        let text = ns.localizedDescription.lowercased()
        return text.contains("permission") || text.contains("not permitted")
    }

    private static func resolved() -> URL? {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey) else { return nil }
        var stale = false
        #if os(macOS)
        return try? URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale)
        #else
        return nil
        #endif
    }
}

#if os(macOS)
private final class BookmarksPanelDelegate: NSObject, NSOpenSavePanelDelegate {
    func panel(_ sender: Any, shouldEnable url: URL) -> Bool {
        BookmarksAccess.accepts(url)
    }

    func panel(_ sender: Any, validate url: URL) throws {
        if BookmarksAccess.grantsChromeAccess(url) { return }
        throw NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError, userInfo: [
            NSLocalizedDescriptionKey: "Choose the Application Support folder.",
        ])
    }

}
#endif
