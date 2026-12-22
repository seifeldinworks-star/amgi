//
//  TagsModelTests.swift
//  BrowseFeatureTests
//

import AnkiClients
import AnkiKit
import ConcurrencyExtras
import Dependencies
import Testing
@testable import BrowseFeature

@Suite("TagsModel")
@MainActor
struct TagsModelTests {
    @Test("only the cards that would change are counted, and they change in one step", arguments: [true, false])
    func changesTheStudyOfATag(suspending: Bool) async throws {
        let queries = LockIsolated<[String]>([])
        let calls = LockIsolated<[String]>([])
        let model = withDependencies {
            $0.cardClient.search = { query in
                queries.withValue { $0.append(query) }
                return [CardID(1), CardID(2)]
            }
            $0.cardClient.suspend = { ids in calls.withValue { $0.append("suspend \(ids.count)") } }
            $0.cardClient.unsuspend = { ids in calls.withValue { $0.append("unsuspend \(ids.count)") } }
        } operation: {
            TagsModel()
        }

        let change = try #require(await model.studyChange(of: "#AK::Cardio", suspending: suspending))
        #expect(change.cards == [CardID(1), CardID(2)])
        #expect(queries.value == ["\(DeckSearch.tagTerm("#AK::Cardio")) \(suspending ? "-is:suspended" : "is:suspended")"])
        #expect(calls.value.isEmpty, "nothing changes before the yes")

        await model.apply(change)
        #expect(calls.value == [suspending ? "suspend 2" : "unsuspend 2"])
        #expect(model.errorMessage == nil)
    }
}
