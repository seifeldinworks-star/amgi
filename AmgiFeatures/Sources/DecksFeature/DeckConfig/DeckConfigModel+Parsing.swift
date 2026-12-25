//
//  DeckConfigModel+Parsing.swift
//  DecksFeature
//
//  Created by Vladimir Gusev on 20.08.2026.
//

import AnkiClients
import AnkiKit
import Dependencies
import Foundation

extension DeckConfigModel {
    func parseSteps(_ text: String) -> [Float] {
        text
            .split(whereSeparator: { $0 == " " || $0 == "," || $0 == "\n" || $0 == "\t" })
            .compactMap { token -> Float? in
                let t = String(token).lowercased()
                if t.hasSuffix("s"), let v = Float(t.dropLast()) { return v / 60 }
                if t.hasSuffix("m"), let v = Float(t.dropLast()) { return v }
                if t.hasSuffix("h"), let v = Float(t.dropLast()) { return v * 60 }
                if t.hasSuffix("d"), let v = Float(t.dropLast()) { return v * 1440 }
                return Float(t)
            }
    }

    func formatSteps(_ values: [Float]) -> String {
        values.map(formatStep).joined(separator: " ")
    }

    private func formatStep(_ step: Float) -> String {
        let fallback = "\(step)m".replacingOccurrences(of: ".0m", with: "m")
        let secs = (Double(step) * 60).rounded()
        guard secs > 0, secs < 2_147_483_648 else { return fallback }
        let whole = Int(secs)
        let (size, suffix) = [(86_400, "d"), (3600, "h"), (60, "m"), (1, "s")].first { whole % $0.0 == 0 }!
        let text = "\(whole / size)\(suffix)"
        // Exact round-trip only: rslib recomputes in-progress cards' remaining steps when the saved steps differ.
        return parseSteps(text) == [step] ? text : fallback
    }

    func parseFloats(_ text: String) -> [Float] {
        text
            .split(whereSeparator: { $0 == " " || $0 == "," || $0 == "\n" || $0 == "\t" })
            .compactMap { Float($0) }
    }

    func formatWeights(_ values: [Float]) -> String {
        values.map { String(format: "%.4f", $0) }.joined(separator: ", ")
    }

    func currentWeights(from cfg: DeckConfig.Config) -> [Float] {
        if !cfg.fsrsParams6.isEmpty { return cfg.fsrsParams6 }
        if !cfg.fsrsParams5.isEmpty { return cfg.fsrsParams5 }
        return cfg.fsrsParams4
    }

    /// The cards whose answers FSRS learns from. Suspended ones count too: how
    /// they were remembered says as much, and there can be many more of them.
    var optimizerSearch: String { customSearch ?? presetSearch }

    /// The cards the simulator takes for those still studied.
    var simulatorSearch: String { customSearch ?? "\(presetSearch) -is:suspended" }

    /// Set in Anki on the Mac, in the options of the preset.
    private var customSearch: String? {
        let trimmed = options.paramSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Heuristic mirrored from upstream Anki: only relearning steps that fit
    /// inside one day are passed to the optimizer, so a "10m 1d" relearn
    /// schedule contributes 1, not 2.
    func relearningStepsInDay(_ steps: [Float]) -> UInt32 {
        var count: UInt32 = 0
        var accumulated: Float = 0
        for step in steps {
            accumulated += step
            if accumulated >= 1440 { break }
            count += 1
        }
        return count
    }

    /// Anki stores a day as "2026-01-31". None is "", or 1970-01-01 from older versions.
    static func day(from text: String, in timeZone: TimeZone) -> Date? {
        text == "1970-01-01" ? nil : try? Date(text, strategy: dayFormat(in: timeZone))
    }

    static func dayFormat(in timeZone: TimeZone) -> Date.ISO8601FormatStyle {
        Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day()
    }
}
