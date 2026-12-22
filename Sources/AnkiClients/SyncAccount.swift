import AnkiKit
import AnkiServices
public import AnkiSync
import Dependencies

/// What this profile syncs with, as the screens show it.
public struct SyncAccount: Sendable, Equatable {
    /// The Mac to sync with. Replaces the server.
    public var mac: String?
    public var server: String?
    public var username: String?
    public var isSignedIn: Bool
    /// The saved server is one the app no longer syncs with.
    public var isServerUnsupported: Bool

    public init(
        mac: String? = nil, server: String? = nil, username: String? = nil,
        isSignedIn: Bool = false, isServerUnsupported: Bool = false
    ) {
        self.mac = mac
        self.server = server
        self.username = username
        self.isSignedIn = isSignedIn
        self.isServerUnsupported = isServerUnsupported
    }

    public var canSync: Bool { mac != nil || (server != nil && isSignedIn) }

    /// Tells why a sync that once worked has to be set up again.
    public var notice: String? {
        isServerUnsupported ? SyncEndpoint.ValidationError.unsupportedServer.errorDescription : nil
    }

    static func saved() -> Self {
        Self(
            mac: KeychainHelper.loadMac()?.name,
            server: KeychainHelper.loadEndpoint(),
            username: KeychainHelper.loadUsername(),
            isSignedIn: KeychainHelper.loadHostKey()?.isEmpty == false,
            isServerUnsupported: KeychainHelper.hasUnsupportedEndpoint
        )
    }
}

extension SyncClient {
    /// What the engine needs to talk to the server.
    static func credentials() throws -> (endpoint: String, hostKey: String) {
        let endpoint = try KeychainHelper.syncEndpoint()
        guard let key = KeychainHelper.loadHostKey(), !key.isEmpty else { throw SyncError.authFailed }
        return (endpoint, key)
    }

    /// Links this profile with the Mac called `name`, which shows `code`.
    /// From then on it syncs with that Mac and no longer with a server.
    public static func pair(mac name: String, code: String, phoneName: String) async throws {
        let profile = ProfileScope.current()
        guard let address = await MacBrowser.address(of: name) else { throw SyncError.macUnreachable(name: name) }
        let pairing = try await MacConnection.pair(
            name: name, host: address.host, port: address.port, code: code, phoneName: phoneName
        )
        try Task.checkCancellation()
        guard ProfileScope.current() == profile else { throw CancellationError() }
        try KeychainHelper.saveMac(pairing)
    }

    /// Signs in to `server` and stores it with the credentials. Nothing is
    /// stored unless the server accepts them.
    public static func login(server: String, username: String, password: String) async throws {
        @Dependency(\.syncService) var syncService

        let profile = ProfileScope.current()
        let previous = KeychainHelper.loadEndpoint()
        let endpoint = try SyncEndpoint.normalized(server)
        let hostKey = try await syncService.login(endpoint, username, password)
        try Task.checkCancellation()
        guard ProfileScope.current() == profile, KeychainHelper.loadEndpoint() == previous else {
            throw CancellationError()
        }
        guard !hostKey.isEmpty else { throw SyncError.authFailed }
        try KeychainHelper.saveEndpoint(endpoint)
        try KeychainHelper.saveHostKey(hostKey)
        try KeychainHelper.saveUsername(username)
        KeychainHelper.deleteMac()
    }

    /// Leaves the Mac, or signs out of the server and keeps its address
    /// unless `forgettingServer`.
    static func forgetAccount(forgettingServer: Bool) {
        guard KeychainHelper.loadMac() == nil else { return KeychainHelper.deleteMac() }
        if forgettingServer { KeychainHelper.deleteEndpoint() }
        KeychainHelper.deleteCurrentEndpoint()
        KeychainHelper.deleteHostKey()
        KeychainHelper.deleteUsername()
    }
}
