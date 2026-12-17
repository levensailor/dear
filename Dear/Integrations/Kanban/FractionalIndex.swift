import Foundation

/// Order keys that sort between two others, ported from rocicorp/fractional-indexing (CC0) with its default
/// alphabets: base-62 digits and A–Z/a–z integer heads. The web uses the npm package, and
/// `shared/kanban-fixtures.json` holds keys both must produce.
enum FractionalIndex {
    struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    private static let digits = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz".utf8)
    private static let heads = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz".utf8)
    private static let digitIndex = table(digits)
    private static let headIndex = table(heads)
    private static let zero = digits[0]
    private static let smallestInteger = [heads[0]] + Array(repeating: digits[0], count: heads.count / 2)

    private static func table(_ alphabet: [UInt8]) -> [Int] {
        var map = Array(repeating: -1, count: 256)
        for (i, c) in alphabet.enumerated() { map[Int(c)] = i }
        return map
    }

    static func keyBetween(_ a: String?, _ b: String?) throws -> String {
        String(decoding: try between(a.map { Array($0.utf8) }, b.map { Array($0.utf8) }), as: UTF8.self)
    }

    static func keysBetween(_ a: String?, _ b: String?, count: Int) throws -> [String] {
        try nKeys(a.map { Array($0.utf8) }, b.map { Array($0.utf8) }, count).map { String(decoding: $0, as: UTF8.self) }
    }

    static func isValid(_ key: String) -> Bool {
        let bytes = Array(key.utf8)
        guard !bytes.isEmpty, bytes.allSatisfy({ $0 < 128 && digitIndex[Int($0)] >= 0 }) else { return false }
        return (try? validate(bytes)) != nil
    }

    private static func less(_ a: [UInt8], _ b: [UInt8]) -> Bool { a.lexicographicallyPrecedes(b) }

    private static func digit(_ c: UInt8) throws -> Int {
        let i = digitIndex[Int(c)]
        guard i >= 0 else { throw Failure(description: "invalid digit") }
        return i
    }

    private static func midpoint(_ a: [UInt8], _ b: [UInt8]?) throws -> [UInt8] {
        if let b, !less(a, b) { throw Failure(description: "\(a) >= \(b)") }
        if a.last == zero || (b?.last == zero) { throw Failure(description: "trailing zero") }
        if let b {
            var n = 0
            while n < b.count && (n < a.count ? a[n] : zero) == b[n] { n += 1 }
            if n > 0 { return Array(b[0..<n]) + (try midpoint(Array(a.dropFirst(n)), Array(b.dropFirst(n)))) }
        }
        let digitA = a.isEmpty ? 0 : try digit(a[0])
        let digitB = try b.map { try digit($0[0]) } ?? digits.count
        if digitB - digitA > 1 {
            return [digits[(digitA + digitB + 1) / 2]]
        }
        if let b, b.count > 1 { return [b[0]] }
        return [digits[digitA]] + (try midpoint(Array(a.dropFirst()), nil))
    }

    private static func integerLength(_ head: UInt8) throws -> Int {
        let i = headIndex[Int(head)]
        guard i >= 0 else { throw Failure(description: "invalid order key head") }
        let half = heads.count / 2
        return i < half ? half - i + 1 : i - half + 2
    }

    private static func integerPart(_ key: [UInt8]) throws -> [UInt8] {
        guard let head = key.first else { throw Failure(description: "empty order key") }
        let length = try integerLength(head)
        guard length <= key.count else { throw Failure(description: "invalid order key") }
        return Array(key[0..<length])
    }

    private static func validate(_ key: [UInt8]) throws {
        if key == smallestInteger { throw Failure(description: "invalid order key") }
        let int = try integerPart(key)
        if key.count > int.count, key.last == zero { throw Failure(description: "invalid order key") }
        for c in key.dropFirst() { _ = try digit(c) }
    }

    private static func validateInteger(_ int: [UInt8]) throws {
        guard let head = int.first, int.count == (try integerLength(head)) else { throw Failure(description: "invalid integer part") }
    }

    private static func increment(_ x: [UInt8]) throws -> [UInt8]? {
        try validateInteger(x)
        let head = x[0]
        var trailing: [UInt8] = []
        var i = x.count - 1
        while i >= 1 {
            let d = try digit(x[i]) + 1
            if d == digits.count {
                trailing.insert(zero, at: 0)
            } else {
                return [head] + Array(x[1..<i]) + [digits[d]] + trailing
            }
            i -= 1
        }
        let index = headIndex[Int(head)]
        if index == heads.count - 1 { return nil }
        let next = heads[index + 1]
        let delta = try integerLength(next) - integerLength(head)
        return [next] + (delta > 0 ? trailing + [zero] : delta < 0 ? Array(trailing.dropFirst()) : trailing)
    }

    private static func decrement(_ x: [UInt8]) throws -> [UInt8]? {
        try validateInteger(x)
        let head = x[0]
        let last = digits[digits.count - 1]
        var trailing: [UInt8] = []
        var i = x.count - 1
        while i >= 1 {
            let d = try digit(x[i]) - 1
            if d == -1 {
                trailing.insert(last, at: 0)
            } else {
                return [head] + Array(x[1..<i]) + [digits[d]] + trailing
            }
            i -= 1
        }
        let index = headIndex[Int(head)]
        if index == 0 { return nil }
        let next = heads[index - 1]
        let delta = try integerLength(next) - integerLength(head)
        return [next] + (delta > 0 ? trailing + [last] : delta < 0 ? Array(trailing.dropFirst()) : trailing)
    }

    private static func between(_ low: [UInt8]?, _ high: [UInt8]?) throws -> [UInt8] {
        var a = low, b = high
        if let a { try validate(a) }
        if let b { try validate(b) }
        if let x = a, let y = b, less(y, x) { a = y; b = x }
        guard let a else {
            guard let b else { return [heads[heads.count / 2], digits[0]] }
            let ib = try integerPart(b)
            let fb = Array(b.dropFirst(ib.count))
            if ib == smallestInteger { return ib + (try midpoint([], fb)) }
            if less(ib, b) { return ib }
            guard let res = try decrement(ib) else { throw Failure(description: "cannot decrement any more") }
            return res
        }
        guard let b else {
            let ia = try integerPart(a)
            let fa = Array(a.dropFirst(ia.count))
            if let i = try increment(ia) { return i }
            return ia + (try midpoint(fa, nil))
        }
        let ia = try integerPart(a)
        let fa = Array(a.dropFirst(ia.count))
        let ib = try integerPart(b)
        let fb = Array(b.dropFirst(ib.count))
        if ia == ib { return ia + (try midpoint(fa, fb)) }
        guard let i = try increment(ia) else { throw Failure(description: "cannot increment any more") }
        if less(i, b) { return i }
        return ia + (try midpoint(fa, nil))
    }

    private static func nKeys(_ a: [UInt8]?, _ b: [UInt8]?, _ n: Int) throws -> [[UInt8]] {
        if n <= 0 { return [] }
        if n == 1 { return [try between(a, b)] }
        if b == nil {
            var c = try between(a, b)
            var result = [c]
            for _ in 0..<(n - 1) {
                c = try between(c, b)
                result.append(c)
            }
            return result
        }
        if a == nil {
            var c = try between(a, b)
            var result = [c]
            for _ in 0..<(n - 1) {
                c = try between(a, c)
                result.append(c)
            }
            return result.reversed()
        }
        let mid = n / 2
        let c = try between(a, b)
        return try nKeys(a, c, mid) + [c] + nKeys(c, b, n - mid - 1)
    }
}
