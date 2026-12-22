public import Foundation
import Network
import Synchronization

/// Finds Macs whose Anki runs the Amgi add-on, through Bonjour.
public enum MacBrowser {
    private static let type = "_amgi-sync._tcp"

    /// The names of the Macs in reach, again after every change. Nil while the
    /// system does not let the app look, which includes the time it asks the
    /// user for permission.
    public static func names() -> AsyncStream<[String]?> {
        AsyncStream { continuation in
            let browser = NWBrowser(for: .bonjour(type: type, domain: nil), using: .tcp)
            browser.browseResultsChangedHandler = { results, _ in
                continuation.yield(results.compactMap {
                    if case .service(let name, _, _, _) = $0.endpoint { name } else { nil }
                }.sorted())
            }
            browser.stateUpdateHandler = { state in
                switch state {
                case .waiting: continuation.yield(nil)
                case .failed:
                    continuation.yield(nil)
                    continuation.finish()
                default: break
                }
            }
            continuation.onTermination = { _ in browser.cancel() }
            browser.start(queue: .global(qos: .userInitiated))
        }
    }

    /// Where the Mac called `name` is now. Nil when it does not answer.
    public static func address(of name: String, timeout: TimeInterval = 5) async -> (host: String, port: Int)? {
        let parameters = NWParameters.tcp
        // The add-on listens on IPv4 only.
        (parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = .v4
        let connection = NWConnection(to: .service(name: name, type: type, domain: "local", interface: nil), using: parameters)
        defer { connection.cancel() }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<(host: String, port: Int)?, Never>) in
                let pending = Mutex<CheckedContinuation<(host: String, port: Int)?, Never>?>(continuation)
                let finish: @Sendable ((host: String, port: Int)?) -> Void = { address in
                    pending.withLock { waiting in
                        defer { waiting = nil }
                        return waiting
                    }?.resume(returning: address)
                }
                connection.stateUpdateHandler = { state in
                    switch state {
                    case .ready:
                        guard case .hostPort(let host, let port) = connection.currentPath?.remoteEndpoint else { return finish(nil) }
                        // Without the interface that Network puts after a "%".
                        finish(("\(host)".split(separator: "%").first.map(String.init) ?? "", Int(port.rawValue)))
                    case .failed, .cancelled: finish(nil)
                    default: break
                    }
                }
                connection.start(queue: .global(qos: .userInitiated))
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { finish(nil) }
            }
        } onCancel: {
            connection.cancel()
        }
    }
}
