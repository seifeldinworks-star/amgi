public import Foundation

/// The steps of a merge, in order.
public enum MergeStep: Sendable, Equatable, CaseIterable {
    case backup, download, combine, upload
}

/// Why a sync stopped. The words for it are in this module's catalog, so the
/// phone, the watch and Shortcuts all show the same translated text.
public enum SyncError: LocalizedError, Sendable, Equatable {
    case authFailed
    /// Both sides changed in a way a normal sync cannot join.
    case fullSyncRequired
    /// The server has no cards yet.
    case fullUploadRequired
    case noCollection
    case cardsKeptChanging
    case macUnreachable(name: String)
    /// A server on the user's own network does not answer.
    case serverUnreachable(address: String)
    case unknownServerState(Int)
    /// The cards here could not be copied, so the download that would have
    /// replaced them did not start.
    case safetyCopyFailed(reason: String)
    /// `backupPath` holds the cards from before the merge.
    case mergeFailed(MergeStep, reason: String, backupPath: String?)
    /// Text from the engine, the server or the Mac.
    case other(String)

    public var errorDescription: String? {
        switch self {
        case .authFailed:
            text("The username or password is wrong.")
        case .fullSyncRequired:
            text("This device and the server no longer match. Open Ranvier and tap Sync to choose what to keep.")
        case .fullUploadRequired:
            text("The server has no cards yet. Open Ranvier and tap Sync to upload yours.")
        case .noCollection:
            text("No collection is open.")
        case .cardsKeptChanging:
            text("The cards kept changing during the sync. Try again.")
        case .macUnreachable(let name):
            text("Can’t reach Anki on \(name). Open Anki there and check that both devices use the same Wi-Fi.")
        case .serverUnreachable(let address):
            text("Can’t reach \(address). Check that the computer is on and on the same network, and that Ranvier is allowed in Settings > Privacy & Security > Local Network.")
        case .unknownServerState(let state):
            text("The server sent an answer this app does not know (\(state)). Nothing was transferred.")
        case .safetyCopyFailed(let reason):
            [text("Nothing was downloaded, because a copy of your cards could not be saved first. Your cards are unchanged."), reason]
                .joined(separator: "\n")
        case .mergeFailed(let step, let reason, let backupPath):
            [step.failure, reason, backupPath == nil ? nil : text("Your cards are safe in Settings > Backups.")]
                .compactMap(\.self).joined(separator: "\n")
        case .other(let message):
            message
        }
    }
}

private extension MergeStep {
    var failure: String {
        switch self {
        case .backup: text("The merge did not start, because your cards could not be backed up.")
        case .download: text("The merge stopped during the download.")
        case .combine: text("The merge stopped while combining the cards.")
        case .upload: text("The merge stopped during the upload.")
        }
    }
}

func text(_ value: String.LocalizationValue) -> String {
    String(localized: value, bundle: #bundle)
}
