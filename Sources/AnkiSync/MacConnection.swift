import CryptoKit
public import Foundation
import Security

/// Talks to the add-on in Anki on the Mac.
public struct MacConnection: Sendable {
    public struct Refusal: Error, Decodable, LocalizedError, Sendable, Equatable {
        public let reason: String
        public let message: String

        public init(reason: String, message: String) {
            self.reason = reason
            self.message = message
        }

        public var errorDescription: String? { message }
    }

    /// One entry of a media list. On the wire: `[name, size, time changed]`.
    public struct MediaFile: Codable, Sendable, Equatable {
        public let name: String
        public let size: Int
        public let changed: Int

        public init(name: String, size: Int, changed: Int) {
            self.name = name
            self.size = size
            self.changed = changed
        }

        public init(from decoder: any Decoder) throws {
            var values = try decoder.unkeyedContainer()
            name = try values.decode(String.self)
            size = try values.decode(Int.self)
            changed = try values.decode(Int.self)
        }

        public func encode(to encoder: any Encoder) throws {
            var values = encoder.unkeyedContainer()
            try values.encode(name)
            try values.encode(size)
            try values.encode(changed)
        }
    }

    private let host: String
    private let port: Int
    private let token: String
    private let session: URLSession
    private let pin: CertificatePin

    public init(_ pairing: MacPairing) {
        self.init(host: pairing.host, port: pairing.port, token: pairing.token, pin: CertificatePin(expected: pairing.fingerprint))
    }

    private init(host: String, port: Int, token: String, pin: CertificatePin) {
        self.host = host
        self.port = port
        self.token = token
        self.pin = pin
        let configuration = URLSessionConfiguration.ephemeral
        // How long the Mac may stay silent. A merge can take a while.
        configuration.timeoutIntervalForRequest = 120
        configuration.waitsForConnectivity = false
        session = URLSession(configuration: configuration, delegate: pin, delegateQueue: nil)
    }

    // MARK: - Requests

    public static func pair(
        name: String, host: String, port: Int, code typed: String, phoneName: String
    ) async throws -> MacPairing {
        struct Request: Encodable { let name, proof: String }
        struct Answer: Decodable { let id, token, proof: String }

        let code = MacPairing.normalizedCode(typed)
        let pin = CertificatePin(expected: nil)
        let connection = MacConnection(host: host, port: port, token: "", pin: pin)
        defer { connection.close() }
        // The proof covers the certificate, so it has to be seen before the
        // proof is made. The Mac answers this with an error, which is fine.
        _ = try? await connection.send("/v1/hello", Data())
        guard let fingerprint = pin.seen else { throw URLError(.cannotConnectToHost) }
        // Everything after this must come from the same certificate.
        pin.expect(fingerprint)
        let proof = MacPairing.proof(code: code, side: "phone", fingerprint: fingerprint, phoneName)
        let body = try JSONEncoder().encode(Request(name: phoneName, proof: proof))
        let answer = try JSONDecoder().decode(Answer.self, from: await connection.send("/v1/pair", body))
        guard answer.proof == MacPairing.proof(
            code: code, side: "mac", fingerprint: fingerprint, answer.id, answer.token
        ) else { throw URLError(.serverCertificateUntrusted) }
        return MacPairing(
            name: name, host: host, port: port, fingerprint: fingerprint, phoneID: answer.id, token: answer.token
        )
    }

    /// Sends the closed collection file and turns it into the merged one. Only
    /// what differs travels. After an error the file is of no use.
    public func exchange(collection: URL) async throws {
        let changes = collection.appendingPathExtension("changes")
        defer { try? FileManager.default.removeItem(at: changes) }
        try CollectionChanges.write(of: collection, since: await send("/v1/sync/blocks", Data()), to: changes)
        let answer = try await download("/v1/sync", Data(contentsOf: changes, options: .alwaysMapped))
        defer { try? FileManager.default.removeItem(at: answer) }
        try CollectionChanges.apply(answer, to: collection)
    }

    public func mediaList() async throws -> [MediaFile] {
        try await JSONDecoder().decode([MediaFile].self, from: send("/v1/media/list", Data()))
    }

    public func mediaHashes(_ names: [String]) async throws -> [String: String] {
        try await JSONDecoder().decode([String: String].self, from: send("/v1/media/hash", JSONEncoder().encode(names)))
    }

    /// Returns a temporary file for `MediaPack.unpack`.
    public func media(_ names: [String]) async throws -> URL {
        try await download("/v1/media/get", JSONEncoder().encode(names))
    }

    public func add(mediaPack: URL) async throws {
        _ = try await send("/v1/media/put", Data(contentsOf: mediaPack, options: .alwaysMapped))
    }

    public func close() { session.finishTasksAndInvalidate() }

    // MARK: - Transport

    private func request(_ path: String, _ body: Data) throws -> URLRequest {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = host
        parts.port = port
        parts.path = path
        guard let url = parts.url else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        return request
    }

    private func send(_ path: String, _ body: Data) async throws -> Data {
        let (data, response) = try await trusted { try await session.data(for: request(path, body)) }
        try Self.check(response, data)
        return data
    }

    private func download(_ path: String, _ body: Data) async throws -> URL {
        let (file, response) = try await trusted { try await session.download(for: request(path, body)) }
        if (response as? HTTPURLResponse)?.statusCode != 200 {
            defer { try? FileManager.default.removeItem(at: file) }
            try Self.check(response, Data(contentsOf: file))
        }
        return file
    }

    /// Another certificate means another Mac, or Anki was set up anew there.
    /// The system reports that as a cancelled request.
    private func trusted<Answer>(_ ask: () async throws -> Answer) async throws -> Answer {
        do {
            return try await ask()
        } catch let error as URLError where error.code == .cancelled && pin.refused {
            throw Refusal(reason: "not_paired", message: "This phone is not paired with Anki on this Mac.")
        }
    }

    private static func check(_ response: URLResponse, _ body: Data) throws {
        guard (response as? HTTPURLResponse)?.statusCode != 200 else { return }
        throw (try? JSONDecoder().decode(Refusal.self, from: body)) ?? URLError(.badServerResponse)
    }
}

/// Accepts one certificate instead of asking the system, which knows none of
/// these self-made ones.
private final class CertificatePin: NSObject, URLSessionDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var expected: String?
    private var lastSeen: String?
    private var hasRefused = false

    /// `expected` nil accepts any certificate and remembers it, for pairing.
    init(expected: String?) { self.expected = expected }

    var seen: String? { lock.withLock { lastSeen } }

    var refused: Bool { lock.withLock { hasRefused } }

    func expect(_ fingerprint: String) { lock.withLock { expected = fingerprint } }

    func urlSession(
        _ session: URLSession, didReceive challenge: URLAuthenticationChallenge
    ) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust,
              let leaf = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first
        else { return (.cancelAuthenticationChallenge, nil) }
        let fingerprint = SHA256.hash(data: SecCertificateCopyData(leaf) as Data).hex
        let accepted = lock.withLock {
            lastSeen = fingerprint
            let accepted = expected == nil || expected == fingerprint
            if !accepted { hasRefused = true }
            return accepted
        }
        return accepted ? (.useCredential, URLCredential(trust: trust)) : (.cancelAuthenticationChallenge, nil)
    }
}
