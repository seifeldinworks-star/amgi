//
//  QuestionBank.swift
//  AnkiKit
//

import Foundation

/// A question bank whose questions the AnKing decks name in their tags.
public enum QuestionBank: String, CaseIterable, Codable, Sendable, Identifiable {
    case uworld = "UWorld"
    case amboss = "AMBOSS"
    case nbme = "NBME"
    case usmleRx = "USMLE-Rx"
    case combank = "COMBANK"

    public var id: String { rawValue }

    private var tagName: String {
        switch self {
        case .usmleRx: "usmlerx"
        default: rawValue.lowercased()
        }
    }

    /// The banks a card was made from, with the questions as they are named there.
    public struct Source: Equatable, Sendable, Identifiable {
        public let bank: QuestionBank
        public let questions: [String]

        public var id: QuestionBank { bank }
    }

    public static func sources(in tags: [String]) -> [Source] {
        var questions: [QuestionBank: Set<String>] = [:]
        for tag in tags {
            let parts = tag.components(separatedBy: DeckName.separator)
            for (index, part) in parts.enumerated() {
                let name = part.trimmingPrefix("#").lowercased()
                guard let bank = allCases.first(where: { $0.tagName == name }) else { continue }
                let rest = Array(parts[(index + 1)...])
                questions[bank, default: []].formUnion(part.hasPrefix("#") ? [bank.question(rest)].compactMap(\.self) : [])
                break
            }
        }
        return allCases.compactMap { bank in
            questions[bank].map { Source(bank: bank, questions: $0.sorted { $0.localizedStandardCompare($1) == .orderedAscending }) }
        }
    }

    /// "Step::17247" is question 17247; "Form14::Section_1" is "Form14 Section 1".
    private func question(_ parts: [String]) -> String? {
        let words = parts.map { $0.trimmingPrefix("#").replacingOccurrences(of: "_", with: " ") }.filter { !$0.isEmpty }
        guard let last = words.last else { return nil }
        switch self {
        // An AMBOSS id can hold a "_".
        case .amboss where parts.count == 1 && !parts[0].hasPrefix("#"): return parts[0]
        case .uworld where words.count == 2 && words[0] == "Step": return last
        case .nbme where words.count == 1 && Int(last) != nil: return "Form \(last)"
        default: return words.joined(separator: " ")
        }
    }

    /// Every note made from this bank.
    public var search: String { "\"tag:re:#\(tagName)(::|$)\"" }

    // MARK: - Questions the user types

    /// The question numbers in a pasted list, whatever stands between them. A
    /// search made from the tags, as add-ons copy it, is read as well.
    public func ids(in text: String) -> [String] {
        var seen: Set<String> = []
        return (text.contains(DeckName.separator) ? questionsOfTags(in: text) : numbers(in: text))
            .filter { seen.insert($0).inserted }
    }

    private func numbers(in text: String) -> [String] {
        let allowed: CharacterSet = self == .amboss
            ? .alphanumerics.union(CharacterSet(charactersIn: "-_"))
            : .decimalDigits
        return text.components(separatedBy: allowed.inverted)
            .filter { self == .amboss ? $0.count == 6 : !$0.isEmpty }
    }

    private func questionsOfTags(in text: String) -> [String] {
        text.split { $0.isWhitespace || "\"(),".contains($0) }.compactMap { term in
            // A search puts a "\" before "_".
            question(in: term.trimmingPrefix("tag:").replacingOccurrences(of: "\\", with: ""))
        }
    }

    /// The notes made from these questions. The engine ignores case, and the
    /// ids of AMBOSS do not: check the tags of what it finds with `id(in:)`.
    public func search(ids: [String]) -> String {
        "\"tag:re:#\(tagName)::(Step::)?(\(ids.joined(separator: "|")))$\""
    }

    /// The question number a tag of this bank ends in.
    public func id(in tag: String) -> String? {
        let parts = tag.components(separatedBy: DeckName.separator)
        // UWorld numbers its COMLEX questions separately.
        guard parts.dropLast().contains(where: { $0.lowercased() == "#\(tagName)" }), !parts.contains("COMLEX")
        else { return nil }
        return parts.last
    }

    /// The question of this bank that a tag stands for. Nil for a chapter, and
    /// for a self-assessment, whose questions no test can be made of.
    public func question(in tag: String) -> String? {
        guard self == .uworld || self == .amboss, let id = id(in: tag), numbers(in: id) == [id],
              !tag.lowercased().contains("::self")
        else { return nil }
        return id
    }
}
