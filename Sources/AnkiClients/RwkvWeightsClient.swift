//
//  RwkvWeightsClient.swift
//  AnkiClients
//

import CryptoKit
public import Dependencies
import DependenciesMacros
public import Foundation

/// The file with everything the RWKV network has learned. Its authors allow it
/// for personal use and research only, so it is not part of Amgi: the user
/// downloads it once.
@DependencyClient
public struct RwkvWeightsClient: Sendable {
    /// Nil until it has been downloaded.
    public var file: @Sendable () -> URL?
    public var download: @Sendable () async throws -> Void
    public var remove: @Sendable () throws -> Void
}

extension RwkvWeightsClient: DependencyKey {
    /// Without the file, as for most users.
    public static let testValue = RwkvWeightsClient(file: { nil }, download: {}, remove: {})

    public static let liveValue = live(
        in: .applicationSupportDirectory.appending(path: "RWKV", directoryHint: .isDirectory),
        fetch: { try await URLSession.shared.data(from: $0).0 }
    )

    /// The model "sm118" of 2026-12-17, exactly as it was tested.
    static let source = URL(
        string: "https://raw.githubusercontent.com/JSchoreels/anki/fd2ec2dba48d927e0461f81840c0ed88fd881270/qt/aqt/rwkv_inference/sm118/weights.f32.bin"
    )!
    static let digest = "379168c80e8d546ebac892adda49e9a012b71c92b44cf8c9f94d4202f2530c3c"

    static func live(
        in folder: URL, digest: String = digest, fetch: @escaping @Sendable (URL) async throws -> Data
    ) -> Self {
        // Another version gets another name.
        let file = folder.appending(path: "\(digest.prefix(16)).bin")
        return Self(
            file: { FileManager.default.fileExists(atPath: file.path) ? file : nil },
            download: {
                let data = try await fetch(source)
                guard SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == digest else {
                    throw URLError(.cannotDecodeContentData)
                }
                // An older version is of no use any more.
                try? FileManager.default.removeItem(at: folder)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try data.write(to: file, options: .atomic)
            },
            remove: { try FileManager.default.removeItem(at: file) }
        )
    }
}

extension DependencyValues {
    public var rwkvWeightsClient: RwkvWeightsClient {
        get { self[RwkvWeightsClient.self] }
        set { self[RwkvWeightsClient.self] = newValue }
    }
}
