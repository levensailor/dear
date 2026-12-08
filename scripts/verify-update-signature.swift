// Usage: swift scripts/verify-update-signature.swift <base64 public key> <base64 signature> <file>
// Checks an update's EdDSA signature against the app's SUPublicEDKey, so a mismatched signing key fails the
// release instead of every installed copy rejecting the update.
import CryptoKit
import Foundation

let a = CommandLine.arguments
guard a.count == 4, let pub = Data(base64Encoded: a[1]), let sig = Data(base64Encoded: a[2]),
      let data = FileManager.default.contents(atPath: a[3]),
      let key = try? Curve25519.Signing.PublicKey(rawRepresentation: pub) else {
    FileHandle.standardError.write(Data("usage: verify-update-signature <public key> <signature> <file>\n".utf8))
    exit(2)
}
if key.isValidSignature(sig, for: data) {
    print("update signature matches SUPublicEDKey")
} else {
    FileHandle.standardError.write(Data("update signature does NOT match SUPublicEDKey in Info.plist\n".utf8))
    exit(1)
}
