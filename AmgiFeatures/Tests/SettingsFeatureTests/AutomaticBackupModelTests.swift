import AnkiClients
import AnkiKit
import AppShared
import ConcurrencyExtras
import Dependencies
import Testing
@testable import SettingsFeature

@MainActor
struct AutomaticBackupModelTests {
    @Test func theNumberSetLastIsTheOneThatIsSaved() async {
        let start = BackupLimits(daily: 12, weekly: 10, monthly: 9, minimumIntervalMinutes: 30)
        let saved = LockIsolated<[BackupLimits]>([])
        await withDependencies {
            $0.collectionClient.backupLimits = { start }
            $0.collectionClient.setBackupLimits = { limits in saved.withValue { $0.append(limits) } }
        } operation: {
            let model = AutomaticBackupModel(lifecycle: CollectionLifecycle(profileID: { "test" }))
            await model.load()
            #expect(model.limits == start)
            model.set(\.daily, to: 5)
            model.set(\.daily, to: 4)
            model.set(\.weekly, to: 3)
            await model.waitUntilSaved()
            #expect(saved.value.map(\.daily) == [5, 4, 4])
            // The computer's own setting goes back unchanged.
            #expect(saved.value.last == BackupLimits(daily: 4, weekly: 3, monthly: 9, minimumIntervalMinutes: 30))
        }
    }
}
