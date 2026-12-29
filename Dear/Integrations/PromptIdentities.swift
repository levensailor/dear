#if os(macOS)
import Foundation

/// Detects gh, glab, AWS, Vercel, and Apple identities already on this Mac.
enum PromptIdentities {
    private static let extraPath = ["/opt/homebrew/bin", "/usr/local/bin", NSHomeDirectory() + "/.local/bin", "/usr/bin", "/bin"]

    static func detect() -> PromptCatalog.Identities {
        var ids = PromptCatalog.Identities()
        ids.githubUser = capture(#"Logged in to github\.com (?:account|as) (\S+)"#, run(["gh", "auth", "status", "--hostname", "github.com"]))
        ids.gitlabUser = capture(#"Logged in to \S+ as (\S+)"#, run(["glab", "auth", "status"]))
        ids.gitName = run(["git", "config", "--global", "user.name"]).trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        ids.gitEmail = run(["git", "config", "--global", "user.email"]).trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        ids.sshKeys = sshKeys()
        let aws = awsProfiles()
        ids.awsProfiles = aws.profiles
        ids.awsDefaultRegion = aws.region
        ids.vercelCLILinked = vercelLinked()
        ids.cursorMCPServers = cursorServers()
        ids.appleTeamIDs = appleTeams()
        ids.containerRuntimes = ["docker", "orb", "podman", "kubectl"].filter { which($0) != nil }
        return ids
    }

    static func which(_ tool: String) -> String? {
        let path = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init) + extraPath
        for folder in path {
            let url = URL(fileURLWithPath: folder).appendingPathComponent(tool)
            if FileManager.default.isExecutableFile(atPath: url.path) { return url.path }
        }
        return nil
    }

    static func run(_ args: [String], cwd: URL? = nil, input: String? = nil, timeout: TimeInterval = 8) -> String {
        let exe = args[0].contains("/") ? args[0] : which(args[0])
        guard let exe else { return "" }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: exe)
        process.arguments = Array(args.dropFirst())
        process.currentDirectoryURL = cwd
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = ((env["PATH"] ?? "") + ":" + extraPath.joined(separator: ":"))
        process.environment = env
        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err
        if let input {
            let pipe = Pipe()
            process.standardInput = pipe
            try? process.run()
            pipe.fileHandleForWriting.write(Data(input.utf8))
            try? pipe.fileHandleForWriting.close()
        } else {
            try? process.run()
        }
        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning, Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
        if process.isRunning { process.terminate() }
        let stdout = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let stderr = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return stdout + stderr
    }

    private static func capture(_ pattern: String, _ text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    private static func sshKeys() -> [String] {
        let ssh = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".ssh")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: ssh.path)) ?? []
        return names.filter { $0.hasPrefix("id_") && $0.hasSuffix(".pub") }.sorted()
    }

    private static func awsProfiles() -> (profiles: [String], region: String?) {
        var profiles: [String] = []
        var region: String?
        for name in [".aws/config", ".aws/credentials"] {
            let text = (try? String(contentsOf: URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(name), encoding: .utf8)) ?? ""
            var section = ""
            for line in text.split(separator: "\n") {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("[") && trimmed.hasSuffix("]") {
                    section = String(trimmed.dropFirst().dropLast()).replacingOccurrences(of: "profile ", with: "")
                    if !section.hasPrefix("sso-session"), !profiles.contains(section) { profiles.append(section) }
                } else if trimmed.hasPrefix("region"), region == nil || section == "default" {
                    region = trimmed.split(separator: "=", maxSplits: 1).last?.trimmingCharacters(in: .whitespaces)
                }
            }
        }
        return (profiles, region)
    }

    private static func vercelLinked() -> Bool {
        let paths = [
            "Library/Application Support/com.vercel.cli/auth.json",
            ".vercel/auth.json",
            ".local/share/com.vercel.cli/auth.json",
        ]
        for path in paths {
            let url = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(path)
            if let data = try? Data(contentsOf: url),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               json["token"] != nil { return true }
        }
        return false
    }

    private static func cursorServers() -> [String] {
        let url = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".cursor/mcp.json")
        guard let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let servers = json["mcpServers"] as? [String: Any] else { return [] }
        return servers.keys.sorted()
    }

    private static func appleTeams() -> [String] {
        let text = run(["security", "find-identity", "-v", "-p", "codesigning"])
        let regex = try? NSRegularExpression(pattern: #""(?:Developer ID Application|Apple Distribution|Developer ID Installer)[^"]*\(([A-Z0-9]{10})\)""#)
        let matches = regex?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []
        return Array(Set(matches.compactMap { match -> String? in
            guard let range = Range(match.range(at: 1), in: text) else { return nil }
            return String(text[range])
        })).sorted()
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
#endif
