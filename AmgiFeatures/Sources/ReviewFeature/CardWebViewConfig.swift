//
//  CardWebViewConfig.swift
//  ReviewFeature
//
//  Created by Vladimir Gusev on 01.05.2026.
//

import Foundation
package import Sharing

enum CardWebViewReplayMode: String, Sendable {
    case question
    case answerOnly
    case answerWithQuestion
}

package enum CardWebViewContentAlignment: String, Sendable {
    case top
    case center
}

extension SharedReaderKey where Self == AppStorageKey<CardWebViewContentAlignment>.Default {
    package static var cardContentAlignment: Self {
        Self[.appStorage("review_pref_card_content_alignment"), default: .center]
    }
}
