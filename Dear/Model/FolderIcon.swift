import SwiftUI

/// Unified cross-platform folder & integration icon catalog (Lucide, ISC license).
/// Canonical source of truth: `shared/folder-icons.json`. Every platform renders the exact same 24x24 SVG paths.
struct FolderIconSpec: Identifiable, Hashable {
    let id: String
    let label: String
    let paths: [String]
}

enum FolderIcons {
    static let fallbackID = "folder"

    /// Default canonical icon IDs by lowercase folder name (shared with `shared/folder-icons.json`).
    static let defaults: [String: String] = [
        "repositories": "code",
        "github": "code",
        "gitlab": "git-branch",
        "dev": "laptop",
        "crutch": "mic",
        "work": "briefcase",
        "prompts": "message-square",
        "recipes": "utensils",
        "house projects": "hammer",
        "home maintenance": "bell",
        "band": "music",
    ]

    static let all: [FolderIconSpec] = [
        .init(id: "folder", label: "Folder", paths: [
            "M20 20a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2h-7.9a2 2 0 0 1-1.69-.9L9.6 3.9A2 2 0 0 0 7.93 3H4a2 2 0 0 0-2 2v13a2 2 0 0 0 2 2Z",
        ]),
        .init(id: "mic", label: "Microphone", paths: [
            "M12 2a3 3 0 0 0-3 3v7a3 3 0 0 0 6 0V5a3 3 0 0 0-3-3Z",
            "M19 10v2a7 7 0 0 1-14 0v-2",
            "M12 19v3",
        ]),
        .init(id: "code", label: "Code", paths: [
            "M16 18l6-6-6-6",
            "M8 6l-6 6 6 6",
        ]),
        .init(id: "git-branch", label: "Git Branch", paths: [
            "M6 3v12",
            "M18 9a3 3 0 1 0 0-6 3 3 0 0 0 0 6Z",
            "M6 21a3 3 0 1 0 0-6 3 3 0 0 0 0 6Z",
            "M18 9a9 9 0 0 1-9 9",
        ]),
        .init(id: "laptop", label: "Laptop", paths: [
            "M20 16V7a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v9m16 0H4m16 0 1.28 2.55a1 1 0 0 1-.9 1.45H3.62a1 1 0 0 1-.9-1.45L4 16",
        ]),
        .init(id: "briefcase", label: "Briefcase", paths: [
            "M16 20V4a2 2 0 0 0-2-2h-4a2 2 0 0 0-2 2v16",
            "M4 6h16a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2Z",
        ]),
        .init(id: "message-square", label: "Prompts", paths: [
            "M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2Z",
        ]),
        .init(id: "utensils", label: "Recipes", paths: [
            "M3 2v7c0 1.1.9 2 2 2h4a2 2 0 0 0 2-2V2",
            "M7 2v20",
            "M21 15V2a5 5 0 0 0-5 5v6c0 1.1.9 2 2 2h3Zm0 0v7",
        ]),
        .init(id: "hammer", label: "Projects", paths: [
            "M15 12l-8.373 8.373a1 1 0 1 1-3-3L12 9",
            "M18 15l4-4",
            "M21.5 11.5l-1.914-1.914A2 2 0 0 1 19 8.172V7l-2.26-2.26a6 6 0 0 0-4.202-1.756L9 2.96l.92.82A6.18 6.18 0 0 1 12 8.4V10l2 2h1.172a2 2 0 0 1 1.414.586L18.5 14.5",
        ]),
        .init(id: "bell", label: "Reminders", paths: [
            "M6 8a6 6 0 0 1 12 0c0 7 3 9 3 9H3s3-2 3-9",
            "M10.3 21a1.94 1.94 0 0 0 3.4 0",
        ]),
        .init(id: "music", label: "Music", paths: [
            "M9 18V5l12-2v13",
            "M9 18a3 3 0 1 1-6 0 3 3 0 0 1 6 0Z",
            "M21 16a3 3 0 1 1-6 0 3 3 0 0 1 6 0Z",
        ]),
        .init(id: "book-open", label: "Reading", paths: [
            "M2 3h6a4 4 0 0 1 4 4v14a3 3 0 0 0-3-3H2Z",
            "M22 3h-6a4 4 0 0 0-4 4v14a3 3 0 0 1 3-3h7Z",
        ]),
        .init(id: "bookmark", label: "Bookmark", paths: [
            "M19 21l-7-4-7 4V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2Z",
        ]),
        .init(id: "calendar", label: "Calendar", paths: [
            "M8 2v4",
            "M16 2v4",
            "M5 4h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2Z",
            "M3 10h18",
        ]),
        .init(id: "camera", label: "Camera", paths: [
            "M14.5 4h-5L7 7H4a2 2 0 0 0-2 2v9a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2V9a2 2 0 0 0-2-2h-3l-2.5-3Z",
            "M12 16a3 3 0 1 0 0-6 3 3 0 0 0 0 6Z",
        ]),
        .init(id: "compass", label: "Explore", paths: [
            "M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20Z",
            "M16.24 7.76l-2.12 6.36-6.36 2.12 2.12-6.36 6.36-2.12Z",
        ]),
        .init(id: "database", label: "Database", paths: [
            "M12 8c4.97 0 9-1.34 9-3s-4.03-3-9-3-9 1.34-9 3 4.03 3 9 3Z",
            "M3 5v14c0 1.66 4.03 3 9 3s9-1.34 9-3V5",
            "M3 12c0 1.66 4.03 3 9 3s9-1.34 9-3",
        ]),
        .init(id: "file-text", label: "Document", paths: [
            "M15 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V7Z",
            "M14 2v4a2 2 0 0 0 2 2h4",
            "M10 9H8",
            "M16 13H8",
            "M16 17H8",
        ]),
        .init(id: "flame", label: "Ideas", paths: [
            "M8.5 14.5A2.5 2.5 0 0 0 11 12c0-1.38-.5-2-1-3-1.072-2.143-.224-4.054 2-6 .5 2.5 2 4.9 4 6.5 2 1.6 3 3.5 3 5.5a7 7 0 1 1-14 0c0-1.153.433-2.294 1-3a2.5 2.5 0 0 0 2.5 2.5Z",
        ]),
        .init(id: "globe", label: "Web", paths: [
            "M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20Z",
            "M12 2a14.5 14.5 0 0 0 0 20 14.5 14.5 0 0 0 0-20",
            "M2 12h20",
        ]),
        .init(id: "heart", label: "Personal", paths: [
            "M19 14c1.49-1.46 3-3.21 3-5.5A5.5 5.5 0 0 0 16.5 3c-1.76 0-3 .5-4.5 2-1.5-1.5-2.74-2-4.5-2A5.5 5.5 0 0 0 2 8.5c0 2.3 1.5 4.05 3 5.5l7 7Z",
        ]),
        .init(id: "home", label: "Home", paths: [
            "M15 21v-8a1 1 0 0 0-1-1h-4a1 1 0 0 0-1 1v8",
            "M3 10a2 2 0 0 1 .709-1.528l7-5.999a2 2 0 0 1 2.582 0l7 5.999A2 2 0 0 1 21 10v9a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z",
        ]),
        .init(id: "lightbulb", label: "Lightbulb", paths: [
            "M15 14c.2-1 .7-1.7 1.5-2.5 1-.9 1.5-2.2 1.5-3.5A6 6 0 0 0 6 8c0 1 .2 2.2 1.5 3.5.7.7 1.3 1.5 1.5 2.5",
            "M9 18h6",
            "M10 22h4",
        ]),
        .init(id: "rocket", label: "Launch", paths: [
            "M4.5 16.5c-1.5 1.26-2 5-2 5s3.74-.5 5-2c.71-.84.7-2.13-.09-2.91a2.18 2.18 0 0 0-2.91-.09Z",
            "M12 15l-3-3a22 22 0 0 1 2-3.95A12.88 12.88 0 0 1 22 2c0 2.72-.78 7.5-6 11a22.35 22.35 0 0 1-4 2Z",
            "M9 12H4s.55-3.03 2-4c1.62-1.08 5 0 5 0",
            "M12 15v5s3.03-.55 4-2c1.08-1.62 0-5 0-5",
        ]),
        .init(id: "star", label: "Star", paths: [
            "M12 2l3.09 6.26L22 9.27l-5 4.87 1.18 6.88L12 17.77l-6.18 3.25L7 14.14 2 9.27l6.91-1.01L12 2Z",
        ]),
        .init(id: "terminal", label: "Terminal", paths: [
            "M4 17l6-6-6-6",
            "M12 19h8",
        ]),
    ]

    static let byID: [String: FolderIconSpec] = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    static func spec(for id: String) -> FolderIconSpec {
        byID[id] ?? byID[fallbackID]!
    }

    static func isValidID(_ id: String) -> Bool {
        id.range(of: #"^[a-z][a-z0-9-]{0,31}$"#, options: .regularExpression) != nil
    }

    /// Resolves the canonical icon ID for a folder: explicit synced icon first, then built-in default, then `"folder"`.
    static func resolve(folder: String, overrides: [String: String]) -> String {
        if let explicit = overrides[folder], byID[explicit] != nil { return explicit }
        let lower = folder.lowercased()
        if let mapped = defaults[lower] { return mapped }
        if let top = lower.split(separator: "/").first.map(String.init), let mapped = defaults[top] { return mapped }
        return fallbackID
    }
}

/// Renders a canonical 24x24 Lucide vector icon identically to Dear Web.
struct FolderIconView: View {
    let iconID: String
    var size: CGFloat = 15
    var lineWidth: CGFloat = 1.65

    var body: some View {
        let spec = FolderIcons.spec(for: iconID)
        SVGPathsShape(paths: spec.paths)
            .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
    }
}

/// Pure SwiftUI SVG path renderer for 24x24 Lucide vector paths (M/L/H/V/C/S/Q/A/Z, absolute & relative).
private struct SVGPathsShape: Shape {
    let paths: [String]

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 24.0
        let tx = rect.minX + (rect.width - 24.0 * scale) / 2.0
        let ty = rect.minY + (rect.height - 24.0 * scale) / 2.0
        var out = Path()
        for d in paths {
            var parser = SVGPathParser(d: d)
            parser.draw(into: &out)
        }
        return out.applying(CGAffineTransform(translationX: tx, y: ty).scaledBy(x: scale, y: scale))
    }
}

private struct SVGPathParser {
    private let chars: [Character]
    private var i = 0

    init(d: String) { self.chars = Array(d) }

    mutating func draw(into path: inout Path) {
        var cur = CGPoint.zero
        var start = CGPoint.zero
        var lastCtrl: CGPoint?
        var cmd: Character = " "

        while true {
            skipWS()
            guard i < chars.count else { break }
            if chars[i].isLetter {
                cmd = chars[i]; i += 1
            } else if cmd == "M" {
                cmd = "L"
            } else if cmd == "m" {
                cmd = "l"
            }
            switch cmd {
            case "M", "m":
                guard let x = nextNumber(), let y = nextNumber() else { return }
                cur = cmd == "m" ? CGPoint(x: cur.x + x, y: cur.y + y) : CGPoint(x: x, y: y)
                path.move(to: cur); start = cur; lastCtrl = nil
            case "L", "l":
                guard let x = nextNumber(), let y = nextNumber() else { return }
                cur = cmd == "l" ? CGPoint(x: cur.x + x, y: cur.y + y) : CGPoint(x: x, y: y)
                path.addLine(to: cur); lastCtrl = nil
            case "H", "h":
                guard let x = nextNumber() else { return }
                cur.x = cmd == "h" ? cur.x + x : x
                path.addLine(to: cur); lastCtrl = nil
            case "V", "v":
                guard let y = nextNumber() else { return }
                cur.y = cmd == "v" ? cur.y + y : y
                path.addLine(to: cur); lastCtrl = nil
            case "C", "c":
                guard let x1 = nextNumber(), let y1 = nextNumber(),
                      let x2 = nextNumber(), let y2 = nextNumber(),
                      let x = nextNumber(), let y = nextNumber() else { return }
                let rel = cmd == "c"
                let c1 = CGPoint(x: rel ? cur.x + x1 : x1, y: rel ? cur.y + y1 : y1)
                let c2 = CGPoint(x: rel ? cur.x + x2 : x2, y: rel ? cur.y + y2 : y2)
                let end = CGPoint(x: rel ? cur.x + x : x, y: rel ? cur.y + y : y)
                path.addCurve(to: end, control1: c1, control2: c2)
                lastCtrl = c2; cur = end
            case "S", "s":
                guard let x2 = nextNumber(), let y2 = nextNumber(),
                      let x = nextNumber(), let y = nextNumber() else { return }
                let rel = cmd == "s"
                let c1 = lastCtrl.map { CGPoint(x: 2 * cur.x - $0.x, y: 2 * cur.y - $0.y) } ?? cur
                let c2 = CGPoint(x: rel ? cur.x + x2 : x2, y: rel ? cur.y + y2 : y2)
                let end = CGPoint(x: rel ? cur.x + x : x, y: rel ? cur.y + y : y)
                path.addCurve(to: end, control1: c1, control2: c2)
                lastCtrl = c2; cur = end
            case "Q", "q":
                guard let x1 = nextNumber(), let y1 = nextNumber(),
                      let x = nextNumber(), let y = nextNumber() else { return }
                let rel = cmd == "q"
                let c1 = CGPoint(x: rel ? cur.x + x1 : x1, y: rel ? cur.y + y1 : y1)
                let end = CGPoint(x: rel ? cur.x + x : x, y: rel ? cur.y + y : y)
                path.addQuadCurve(to: end, control: c1)
                lastCtrl = c1; cur = end
            case "A", "a":
                guard let rx = nextNumber(), let ry = nextNumber(),
                      let rot = nextNumber(), let large = nextFlag(), let sweep = nextFlag(),
                      let x = nextNumber(), let y = nextNumber() else { return }
                let end = cmd == "a" ? CGPoint(x: cur.x + x, y: cur.y + y) : CGPoint(x: x, y: y)
                addArc(into: &path, from: cur, to: end, rx: rx, ry: ry, xAxisRotation: rot, largeArc: large, sweep: sweep)
                cur = end; lastCtrl = nil
            case "Z", "z":
                path.closeSubpath(); cur = start; lastCtrl = nil
            default:
                return
            }
        }
    }

    private mutating func skipWS() {
        while i < chars.count && (chars[i].isWhitespace || chars[i] == ",") { i += 1 }
    }

    private mutating func nextFlag() -> Bool? {
        skipWS()
        guard i < chars.count, chars[i] == "0" || chars[i] == "1" else { return nil }
        let v = chars[i] == "1"; i += 1
        return v
    }

    private mutating func nextNumber() -> CGFloat? {
        skipWS()
        let start = i
        if i < chars.count && (chars[i] == "+" || chars[i] == "-") { i += 1 }
        var seenDot = false
        while i < chars.count {
            let c = chars[i]
            if c.isNumber { i += 1 }
            else if c == "." && !seenDot { seenDot = true; i += 1 }
            else { break }
        }
        guard i > start, let v = Double(String(chars[start..<i])) else { return nil }
        return CGFloat(v)
    }

    /// W3C SVG 1.1 Appendix F.6.5 endpoint-to-center arc conversion into cubic Beziers.
    private func addArc(into path: inout Path, from p1: CGPoint, to p2: CGPoint, rx inRx: CGFloat, ry inRy: CGFloat,
                        xAxisRotation deg: CGFloat, largeArc: Bool, sweep: Bool) {
        if p1 == p2 { return }
        var rx = abs(inRx), ry = abs(inRy)
        if rx == 0 || ry == 0 { path.addLine(to: p2); return }
        let phi = deg * .pi / 180
        let cosPhi = cos(phi), sinPhi = sin(phi)
        let dx2 = (p1.x - p2.x) / 2, dy2 = (p1.y - p2.y) / 2
        let x1p = cosPhi * dx2 + sinPhi * dy2
        let y1p = -sinPhi * dx2 + cosPhi * dy2

        let lambda = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry)
        if lambda > 1 { let s = sqrt(lambda); rx *= s; ry *= s }

        let rx2 = rx * rx, ry2 = ry * ry, x1p2 = x1p * x1p, y1p2 = y1p * y1p
        let num = max(0, rx2 * ry2 - rx2 * y1p2 - ry2 * x1p2)
        let den = rx2 * y1p2 + ry2 * x1p2
        let coef = (largeArc == sweep ? -1.0 : 1.0) * sqrt(den > 0 ? num / den : 0)
        let cxp = coef * (rx * y1p / ry)
        let cyp = coef * (-ry * x1p / rx)

        let cx = cosPhi * cxp - sinPhi * cyp + (p1.x + p2.x) / 2
        let cy = sinPhi * cxp + cosPhi * cyp + (p1.y + p2.y) / 2

        func angle(_ ux: CGFloat, _ uy: CGFloat, _ vx: CGFloat, _ vy: CGFloat) -> CGFloat {
            let dot = ux * vx + uy * vy
            let len = sqrt(ux * ux + uy * uy) * sqrt(vx * vx + vy * vy)
            let ang = acos(max(-1, min(1, len > 0 ? dot / len : 0)))
            return (ux * vy - uy * vx) < 0 ? -ang : ang
        }

        let ux = (x1p - cxp) / rx, uy = (y1p - cyp) / ry
        let vx = (-x1p - cxp) / rx, vy = (-y1p - cyp) / ry
        let theta1 = angle(1, 0, ux, uy)
        var dTheta = angle(ux, uy, vx, vy)
        if !sweep && dTheta > 0 { dTheta -= 2 * .pi }
        else if sweep && dTheta < 0 { dTheta += 2 * .pi }

        let segs = max(1, Int(ceil(abs(dTheta) / (.pi / 2))))
        let delta = dTheta / CGFloat(segs)
        let t = (4.0 / 3.0) * tan(delta / 4.0)

        for s in 0..<segs {
            let a1 = theta1 + CGFloat(s) * delta
            let a2 = a1 + delta
            let cos1 = cos(a1), sin1 = sin(a1), cos2 = cos(a2), sin2 = sin(a2)
            func map(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                let px = x * rx, py = y * ry
                return CGPoint(x: cosPhi * px - sinPhi * py + cx, y: sinPhi * px + cosPhi * py + cy)
            }
            let c1 = map(cos1 - t * sin1, sin1 + t * cos1)
            let c2 = map(cos2 + t * sin2, sin2 - t * cos2)
            let end = s == segs - 1 ? p2 : map(cos2, sin2)
            path.addCurve(to: end, control1: c1, control2: c2)
        }
    }
}
