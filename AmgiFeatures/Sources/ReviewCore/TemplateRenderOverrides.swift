//
//  TemplateRenderOverrides.swift
//  ReviewCore
//
//  Created by Vladimir Gusev on 20.07.2026.
//

public import AmgiCardWeb
public import AnkiKit
import Foundation
public import Sharing

/// Local-only per-template render-engine overrides (R11), persisted as a JSON
/// `[String: String]` payload — `"<mid>:<ord>"` → `CardRenderEngine` raw —
/// inside a single appStorage key. Never written to the Anki collection, so
/// nothing syncs or conflicts. Pure helpers over the raw payload string; the
/// `@Shared(.appStorage)` wiring lives at the call sites.
public enum TemplateRenderOverrides {
    public static func key(mid: NotetypeID, ord: Int) -> String {
        "\(mid.rawValue):\(ord)"
    }

    /// The template a key was made for.
    public static func template(for key: String) -> (mid: NotetypeID, ord: Int)? {
        let parts = key.split(separator: ":")
        guard parts.count == 2, let mid = Int64(parts[0]), let ord = Int(parts[1]) else { return nil }
        return (NotetypeID(mid), ord)
    }

    public static func engine(for mid: NotetypeID, ord: Int, in raw: String) -> CardRenderEngine? {
        decode(raw)[key(mid: mid, ord: ord)]
    }

    /// Returns the payload with the override set, or removed when `engine`
    /// is nil.
    public static func setting(_ engine: CardRenderEngine?, mid: NotetypeID, ord: Int, in raw: String) -> String {
        var dict = decode(raw)
        dict[key(mid: mid, ord: ord)] = engine
        return encode(dict)
    }

    public static func removing(key: String, in raw: String) -> String {
        var dict = decode(raw)
        dict[key] = nil
        return encode(dict)
    }

    /// All overrides, sorted by key for stable display.
    public static func entries(in raw: String) -> [(key: String, engine: CardRenderEngine)] {
        decode(raw).sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    // MARK: - Codec

    public static func decode(_ raw: String) -> [String: CardRenderEngine] {
        guard let data = raw.data(using: .utf8),
              let dict = try? JSONDecoder().decode([String: String].self, from: data)
        else { return [:] }
        return dict.compactMapValues(CardRenderEngine.init(rawValue:))
    }

    public static func encode(_ dict: [String: CardRenderEngine]) -> String {
        let plain = dict.mapValues(\.rawValue)
        guard let data = try? JSONEncoder().encode(plain) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }
}

extension SharedReaderKey where Self == AppStorageKey<CardRenderEngine>.Default {
    public static var cardRenderEngine: Self {
        Self[.appStorage("review_pref_card_render_engine"), default: .auto]
    }
}
