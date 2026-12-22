//
//  SyncPreferences.swift
//  AppCore
//
//  Created by Vladimir Gusev on 08.08.2026.
//

import AnkiKit
public import Foundation

public enum SyncPreferences {
    public enum Keys {
        static let lastCollectionSyncedAtBase = "sync_pref_collection_last_synced_at"

        public static func lastCollectionSyncedAtForCurrentUser() -> String {
            scoped(lastCollectionSyncedAtBase)
        }

        public static func interruptedForCurrentUser() -> String {
            scoped("sync_pref_interrupted")
        }
    }
}

private extension SyncPreferences.Keys {
    static func scoped(_ base: String) -> String {
        "\(base)__\(SyncPreferences.currentProfileID())"
    }
}

private extension SyncPreferences {
    static func currentProfileID() -> String {
        let selectedUser = ProfileScope.current()
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let mapped = selectedUser.unicodeScalars.map { scalar -> Character in
            allowed.contains(scalar) ? Character(scalar) : "_"
        }
        let profile = String(mapped).trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return profile.isEmpty ? "default" : profile
    }
}
