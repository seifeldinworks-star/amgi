//
//  AuxRequests.swift
//  AnkiProtoBridge
//
//  Created by Vladimir Gusev on 13.09.2026.
//

import Foundation
public import AnkiBackend
public import AnkiKit

// MARK: - findDuplicates

private struct FindDuplicatesResponse: Decodable {
    struct Group: Decodable {
        let notetypeId: Int64
        let value: String
        let noteIds: [Int64]

        enum CodingKeys: String, CodingKey {
            case notetypeId = "notetype_id"
            case value
            case noteIds = "note_ids"
        }
    }

    let groups: [Group]
}

extension Request where Response == [DuplicateGroup] {
    public static var findDuplicates: Self {
        .empty(
            serviceId: ServiceID.aux,
            methodId: AuxMethod.findDuplicates,
            decode: { data in
                try JSONDecoder().decode(FindDuplicatesResponse.self, from: data)
                    .groups
                    .map {
                        DuplicateGroup(
                            notetypeID: NotetypeID($0.notetypeId),
                            value: $0.value,
                            noteIDs: $0.noteIds.map { NoteID($0) }
                        )
                    }
            }
        )
    }
}

// MARK: - mergeReviews

private struct MergeReviewsRequest: Encodable {
    let path: String
}

extension Request where Response == Void {
    /// Adds the reviews and newer card schedules of the closed collection file
    /// at `path` to the open collection, for the cards both of them have.
    public static func mergeReviews(from path: String) -> Self {
        Self(
            serviceId: ServiceID.aux,
            methodId: AuxMethod.mergeReviews,
            encode: { try JSONEncoder().encode(MergeReviewsRequest(path: path)) },
            decode: { _ in () }
        )
    }
}

// MARK: - deckFileProgress

private struct DeckFileProgressRequest: Encodable {
    let path: String
    let take: Bool
}

extension Request where Response == Int {
    /// Returns how many cards here the .apkg at `path` has other progress for.
    /// With `take` it moves into the open collection.
    public static func deckFileProgress(path: String, take: Bool) -> Self {
        Self(
            serviceId: ServiceID.aux,
            methodId: AuxMethod.deckFileProgress,
            encode: { try JSONEncoder().encode(DeckFileProgressRequest(path: path, take: take)) },
            decode: { try JSONDecoder().decode(Int.self, from: $0) }
        )
    }
}
