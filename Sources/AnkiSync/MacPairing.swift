import AnkiKit
import CryptoKit
public import Foundation

/// A Mac whose Anki add-on accepted this phone. See `mac-addon/README.md`.
public struct MacPairing: Codable, Sendable, Equatable {
    /// The Bonjour name.
    public var name: String
    /// Where the Mac was last seen.
    public var host: String
    public var port: Int
    /// SHA-256 of the only certificate to accept.
    public var fingerprint: String
    /// The id the Mac gave this phone.
    public var phoneID: String
    public var token: String

    public init(name: String, host: String, port: Int, fingerprint: String, phoneID: String, token: String) {
        self.name = name
        self.host = host
        self.port = port
        self.fingerprint = fingerprint
        self.phoneID = phoneID
        self.token = token
    }

    /// Proves knowledge of the code together with the certificate this side
    /// sees, so a machine in between cannot pose as the Mac.
    static func proof(code: String, side: String, fingerprint: String, _ parts: String...) -> String {
        let message = ([side, fingerprint] + parts).joined(separator: "\n")
        let key = SymmetricKey(data: Data(code.utf8))
        return HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: key).hex
    }

    /// Accepts the code as shown on the Mac, however it was typed.
    static func normalizedCode(_ typed: String) -> String {
        typed.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }
}

extension Sequence where Element == UInt8 {
    var hex: String { map { String(format: "%02x", $0) }.joined() }
}
