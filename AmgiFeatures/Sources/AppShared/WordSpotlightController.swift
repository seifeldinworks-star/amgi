package import AppCore
import AnkiClients
package import AnkiKit
import Dependencies
package import Foundation
import Theme
package import Observation
import os
import WidgetKit

@MainActor
@Observable
package final class WordSpotlightController {
    package static let shared = WordSpotlightController()
    package var pendingLink: WordSpotlightLink? {
        get { notifications.pendingLink }
        set { notifications.pendingLink = newValue }
    }
    package var error: String? { updateError ?? notifications.error }
    private var updateError: String?
    package private(set) var schedule: WordSpotlightSchedule?
    package private(set) var wordCount = 0
    package var currentWord: SpotlightWord? { schedule?.word(on: .now) }
    package var canAdvance: Bool { wordCount > 1 }
    package var notificationsDenied: Bool { notifications.notificationsDenied }
    private let notifications = WordSpotlightNotifications()

    private let lifecycle: CollectionLifecycle
    private var pendingAdvance = 0
    private var updateTask: Task<Bool, Never>?
    private var publishedPreferences: WordSpotlightPreferences?
    private var savingPreferences = false

    package init(lifecycle: CollectionLifecycle = .shared) {
        self.lifecycle = lifecycle
    }

    package func installNotificationDelegate() {
        notifications.installDelegate()
    }

    /// The words of the profile being left must not stay on the Home Screen.
    func clearForProfileSwitch() {
        pendingLink = nil
        clear()
    }

    /// Drops a profile's Word Spotlight state; for the active profile also clears the widget and reminders.
    package func reset(profileID: String) {
        if profileID == AccountStore.shared.selectedID { clear() }
        WordSpotlightStore.removeProfile(profileID)
    }

    @discardableResult
    package func save(_ preferences: WordSpotlightPreferences, profileID: String) async -> Bool {
        guard profileID == lifecycle.current?.profileID else { return false }
        return await enqueue { try await self.savePreferences(preferences, profileID: profileID) }
    }

    private func savePreferences(_ preferences: WordSpotlightPreferences, profileID: String) async throws -> Bool {
        let original = WordSpotlightStore.preferences(profileID: profileID)
        try WordSpotlightStore.save(preferences, profileID: profileID)
        if onlyRemindersChanged(from: original, to: preferences) {
            updateError = nil
            refreshReminders(preferences, profileID: profileID)
            return true
        }
        savingPreferences = true
        defer { savingPreferences = false }
        let success = await update(advance: false)
        if !success, profileID == AccountStore.shared.selectedID,
           WordSpotlightStore.preferences(profileID: profileID) == preferences {
            try WordSpotlightStore.save(original, profileID: profileID)
        }
        return success
    }

    private func onlyRemindersChanged(from original: WordSpotlightPreferences, to updated: WordSpotlightPreferences) -> Bool {
        original.isConfigured && updated != original
            && updated.sourceID == original.sourceID
            && updated.rotationHours == original.rotationHours
    }

    private func refreshReminders(_ preferences: WordSpotlightPreferences, profileID: String) {
        // Reminder privacy must remain editable when the vocabulary source cannot load.
        let cached = schedule ?? WordSpotlightStore.read()
        let matchingSchedule = cached.flatMap {
            $0.profileID == profileID && $0.source == preferences.sourceID ? $0 : nil
        }
        notifications.update(schedule: matchingSchedule, preferences: preferences)
        publishedPreferences = preferences
    }

    package func requestNotificationPermission() async throws -> Bool {
        try await notifications.requestPermission()
    }

    @discardableResult
    package func refresh(advance: Bool = false) async -> Bool {
        await enqueue { await self.update(advance: advance) }
    }

    /// Foreground and screen-open path: rebuilds only when the published schedule can't serve the next day.
    @discardableResult
    package func refreshIfNeeded() async -> Bool {
        await enqueue {
            let preferences = WordSpotlightStore.preferences(profileID: AccountStore.shared.selectedID)
            if let schedule = self.schedule, self.isFresh(schedule, for: preferences) {
                // Permission may have been granted in iOS Settings while the app was away.
                self.notifications.update(schedule: schedule, preferences: preferences)
                return true
            }
            return await self.update(advance: false)
        }
    }

    private func isFresh(_ schedule: WordSpotlightSchedule, for preferences: WordSpotlightPreferences) -> Bool {
        guard preferences.isConfigured, schedule.profileID == AccountStore.shared.selectedID,
              schedule.source == preferences.sourceID, schedule.intervalHours == preferences.rotationHours,
              schedule.timeZoneID == Calendar.current.timeZone.identifier,
              let expiration = schedule.expiration() else { return false }
        return expiration > Date.now.addingTimeInterval(24 * 3600)
    }

    /// Save and advance must finish before foreground refresh can publish another schedule.
    private func enqueue(_ operation: @escaping @MainActor () async throws -> Bool) async -> Bool {
        guard let token = lifecycle.current else { return false }
        let previous = updateTask
        let task = Task {
            _ = await previous?.value
            guard lifecycle.current == token else { return false }
            do { return try await operation() }
            catch {
                if lifecycle.current == token { self.updateError = error.localizedDescription }
                return false
            }
        }
        updateTask = task
        return await task.value
    }

    private func update(advance: Bool) async -> Bool {
        guard let token = lifecycle.current else { return false }
        if advance { pendingAdvance += 1 }
        let profileID = token.profileID
        updateError = nil
        notifications.error = nil
        let preferences: WordSpotlightPreferences
        do { preferences = try WordSpotlightStore.loadPreferences(profileID: profileID) } catch {
            // Unreadable settings are not "disabled": keep the published widget until the user re-saves.
            pendingAdvance = 0
            updateError = WordSpotlightError.invalidSource.localizedDescription
            return false
        }
        guard preferences.isConfigured else {
            if schedule != nil || WordSpotlightStore.read() != nil { clear() }
            return true
        }
        do {
            let words = try await preview(preferences, profileID: profileID)
            guard lifecycle.current == token else { return false }
            let schedule = try prepareSchedule(from: words, preferences: preferences, profileID: profileID)
            try publish(schedule, wordCount: words.count, preferences: preferences)
            updateError = nil
            return true
        } catch {
            guard lifecycle.current == token else { return false }
            pendingAdvance = 0
            Log.widget.error("Word Spotlight update failed: \(String(describing: error))")
            // A source that no longer exists must not keep serving its old words for two weeks.
            if !savingPreferences, let error = error as? WordSpotlightError,
               error == .invalidSource || error == .noWords { clear() }
            self.updateError = error.localizedDescription
            return false
        }
    }

    private func prepareSchedule(
        from words: [SpotlightWord], preferences: WordSpotlightPreferences, profileID: String
    ) throws -> WordSpotlightSchedule {
        guard !words.isEmpty else { throw WordSpotlightError.noWords }
        return WordSpotlightSchedule.make(
            profileID: profileID, source: preferences.sourceID, words: words,
            previous: WordSpotlightStore.rotation(profileID: profileID),
            intervalHours: preferences.rotationHours, advanceBy: pendingAdvance
        )
    }

    private func publish(_ schedule: WordSpotlightSchedule, wordCount: Int, preferences: WordSpotlightPreferences) throws {
        pendingAdvance = 0
        self.wordCount = wordCount
        if schedule != self.schedule || preferences != publishedPreferences {
            try WordSpotlightStore.write(schedule)
            self.schedule = schedule
            publishedPreferences = preferences
            WidgetCenter.shared.reloadTimelines(ofKind: WordSpotlightStore.widgetKind)
        }
        // Always re-sync reminders (idempotent): permission may have been granted since the last publish.
        notifications.update(schedule: schedule, preferences: preferences)
    }

    /// Reads a draft source without changing the active widget or its reminders.
    package func preview(_ preferences: WordSpotlightPreferences, profileID: String) async throws -> [SpotlightWord] {
        let token = lifecycle.current
        func checkProfile() throws {
            try Task.checkCancellation()
            guard let token, token.profileID == profileID, lifecycle.current == token
            else { throw WordSpotlightError.differentProfile }
        }
        try checkProfile()
        guard preferences.isConfigured else { throw WordSpotlightError.invalidSource }
        return try await WordSpotlightSource.load(preferences, validate: checkProfile)
    }

    package func loadWord(_ link: WordSpotlightLink) async throws -> SpotlightWord {
        guard let token = lifecycle.current, token.profileID == link.profileID else {
            throw WordSpotlightError.differentProfile
        }
        @Dependency(\.noteClient) var noteClient
        @Dependency(\.notetypesClient) var notetypesClient
        guard let note = try await noteClient.fetch(NoteID(link.noteID)) else {
            throw WordSpotlightError.missingWord
        }
        guard lifecycle.current == token else { throw WordSpotlightError.differentProfile }
        let preferences = WordSpotlightStore.preferences(profileID: link.profileID)
        guard note.mid.rawValue == preferences.notetypeID else { throw WordSpotlightError.invalidSource }
        let notetype = try await notetypesClient.get(note.mid)
        guard lifecycle.current == token else { throw WordSpotlightError.differentProfile }
        guard let word = WordSpotlightSource.word(from: note, fields: notetype.fields.map(\.name), preferences: preferences)
        else { throw WordSpotlightError.missingWord }
        return word
    }

    private func clear() {
        pendingAdvance = 0
        schedule = nil
        publishedPreferences = nil
        wordCount = 0
        do { try WordSpotlightStore.clear() } catch { self.updateError = error.localizedDescription }
        WidgetCenter.shared.reloadTimelines(ofKind: WordSpotlightStore.widgetKind)
        notifications.update(schedule: nil, preferences: WordSpotlightPreferences())
    }
}

enum WordSpotlightError: LocalizedError {
    case invalidSource, missingWord, differentProfile, noWords

    var errorDescription: String? {
        switch self {
        case .invalidSource: L("Choose an existing vocabulary deck, note type, and word/meaning fields in Settings.")
        case .missingWord: L("This word is no longer available. It may have been deleted or its fields changed.")
        case .differentProfile: L("This word belongs to another profile. Switch to that profile to view it.")
        case .noWords: L("No eligible words found. Check the selected fields and add vocabulary cards to this deck.")
        }
    }
}
