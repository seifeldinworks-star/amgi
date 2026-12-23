import Foundation
public import AnkiBackend
public import AnkiKit
import AnkiProto
import SwiftProtobuf

extension Request where Response == Bool {
    /// Starts a backup of the cards, without media, as a .colpkg in `folder`,
    /// which must exist. Removes older ones beyond the limits when it is done.
    /// False when nothing changed since the last backup of this app run.
    public static func createBackup(folder: String) -> Self {
        Self(
            serviceId: ServiceID.collection,
            methodId: CollectionOpsMethod.createBackup,
            encode: {
                var proto = Anki_Collection_CreateBackupRequest()
                proto.backupFolder = folder
                // The app decides when one is due. The engine would go by the
                // interval that is meant for the computer.
                proto.force = true
                proto.waitForCompletion = false
                return try proto.serializedData()
            },
            decode: { try Anki_Generic_Bool(serializedBytes: $0).val }
        )
    }
}

extension Request where Response == Void {
    /// Returns when the running backup is written, or throws why it is not.
    /// Skips the backend lock: the cards are already copied, so the app can use
    /// them meanwhile.
    public static var awaitBackupCompletion: Self {
        var request = Self.empty(
            serviceId: ServiceID.collection,
            methodId: CollectionOpsMethod.awaitBackupCompletion,
            decode: { _ in () }
        )
        request.bypassesLock = true
        return request
    }

    public static func setBackupLimits(_ limits: BackupLimits) -> Self {
        Self(
            serviceId: ServiceID.config,
            methodId: ConfigMethod.setPreferences,
            encode: {
                // The engine leaves the groups that are not set as they are.
                var proto = Anki_Config_Preferences()
                proto.backups.daily = UInt32(clamping: limits.daily)
                proto.backups.weekly = UInt32(clamping: limits.weekly)
                proto.backups.monthly = UInt32(clamping: limits.monthly)
                proto.backups.minimumIntervalMins = UInt32(clamping: limits.minimumIntervalMinutes)
                return try proto.serializedData()
            },
            decode: { _ in () }
        )
    }
}

extension Request where Response == BackupLimits {
    public static var backupLimits: Self {
        .empty(
            serviceId: ServiceID.config,
            methodId: ConfigMethod.getPreferences,
            decode: { bytes in
                let limits = try Anki_Config_Preferences(serializedBytes: bytes).backups
                return BackupLimits(
                    daily: Int(limits.daily),
                    weekly: Int(limits.weekly),
                    monthly: Int(limits.monthly),
                    minimumIntervalMinutes: Int(limits.minimumIntervalMins)
                )
            }
        )
    }
}
