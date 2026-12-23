//
//  StatsRequests.swift
//  AnkiProtoBridge
//
//  Created by Vladimir Gusev on 08.05.2026.
//

import Foundation
public import AnkiBackend
public import AnkiKit
import AnkiProto
import SwiftProtobuf

extension Request where Response == GraphsSnapshot {
    /// Fetches the full graphs payload (every chart series the dashboard
    /// needs) for the supplied search filter and lookback window.
    ///
    /// - Parameters:
    ///   - search: backend search expression (`""` means whole collection).
    ///   - days: lookback in days. Wire field is `UInt32`.
    public static func graphs(search: String, days: Int) -> Self {
        .decoded(
            serviceId: ServiceID.stats,
            methodId: StatsMethod.graphs,
            encode: {
                var req = Anki_Stats_GraphsRequest()
                req.search = search
                req.days = UInt32(clamping: max(0, days))
                return try req.serializedData()
            }
        )
    }
}

extension Request where Response == CardInfo {
    /// One card's numbers and all its answers.
    public static func cardInfo(_ cardId: CardID) -> Self {
        .decoded(
            serviceId: ServiceID.stats,
            methodId: StatsMethod.cardStats,
            encode: {
                var proto = Anki_Cards_CardId()
                proto.cid = cardId.rawValue
                return try proto.serializedData()
            }
        )
    }
}
