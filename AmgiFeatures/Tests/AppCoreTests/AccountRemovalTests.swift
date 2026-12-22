//
//  AccountRemovalTests.swift
//  AppCoreTests
//

import Foundation
import Testing
@testable import AppCore

@Suite(.serialized) @MainActor struct AccountRemovalTests {
    private func makeProfile() throws -> (AmgiAccount, URL) {
        let account = try AccountStore.shared.add(displayName: "Removal \(UUID().uuidString)")
        let folder = AccountStore.profileDirectory(for: account.id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: folder.appendingPathComponent("collection.anki2"))
        return (account, folder)
    }

    @Test func removesTheFilesWithTheProfile() async throws {
        let (account, folder) = try makeProfile()
        try await AccountStore.shared.remove(account, deleteFiles: true)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(!AccountStore.shared.accounts.contains(account))
    }

    @Test func keepsTheProfileWhenItsFilesStay() async throws {
        let (account, folder) = try makeProfile()
        let locked: (Bool) throws -> Void = {
            try FileManager.default.setAttributes([.posixPermissions: $0 ? 0o500 : 0o700], ofItemAtPath: folder.path)
        }
        try locked(true)
        await #expect(throws: (any Error).self) {
            try await AccountStore.shared.remove(account, deleteFiles: true)
        }
        #expect(AccountStore.shared.accounts.contains(account))

        try locked(false)
        try await AccountStore.shared.remove(account, deleteFiles: true)
        #expect(!AccountStore.shared.accounts.contains(account))
    }
}
