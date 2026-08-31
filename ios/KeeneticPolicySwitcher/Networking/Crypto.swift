import CryptoKit
import Foundation

/// Keenetic's RCI challenge-response hash (docs/api-notes.md §1):
///
///     md5 = MD5("<login>:<realm>:<password>")   (hex)
///     sha = SHA256("<challenge>" + md5)          (hex)
///
/// `sha` is sent as the "password" field of `POST /auth`. Port of the Go
/// client's `computeAuthResponse` (web/internal/keenetic/auth.go) — must
/// produce byte-identical hex strings for interoperability.
enum Crypto {
    static func computeAuthResponse(login: String, realm: String, password: String, challenge: String) -> String {
        let md5Digest = Insecure.MD5.hash(data: Data("\(login):\(realm):\(password)".utf8))
        let md5Hex = md5Digest.map { String(format: "%02x", $0) }.joined()

        let shaDigest = SHA256.hash(data: Data("\(challenge)\(md5Hex)".utf8))
        return shaDigest.map { String(format: "%02x", $0) }.joined()
    }
}
