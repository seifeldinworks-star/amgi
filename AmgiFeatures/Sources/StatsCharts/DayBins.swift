//
//  DayBins.swift
//  StatsCharts
//

import Foundation
import Theme

/// Days gathered into at most a few dozen equal steps, so that a year reads as
/// a shape and one quiet Sunday does not.
struct DayBins {
    struct Bin: Identifiable {
        let days: ClosedRange<Int>
        var id: Int { days.lowerBound }
        var middle: Double { Double(days.lowerBound + days.upperBound) / 2 }

        /// The daily average, days without anything included.
        func average(_ count: (Int) -> Int) -> Double {
            Double(days.reduce(0) { $0 + count($1) }) / Double(days.count)
        }

        var spoken: String {
            days.count == 1
                ? ChartSpeech.day(days.lowerBound)
                : L("\(ChartSpeech.day(days.lowerBound)) to \(ChartSpeech.day(days.upperBound))")
        }
    }

    let bins: [Bin]
    let size: Int

    static let most = 31

    /// - Parameter anchoredAtEnd: whether today is the last day, whose step must
    ///   be a whole one.
    init(_ days: ClosedRange<Int>, anchoredAtEnd: Bool) {
        size = days.count <= Self.most ? 1 : max(7, (days.count + Self.most - 1) / Self.most)
        let size = size
        bins = if anchoredAtEnd {
            stride(from: days.upperBound, through: days.lowerBound, by: -size).reversed().map {
                Bin(days: max(days.lowerBound, $0 - size + 1)...$0)
            }
        } else {
            stride(from: days.lowerBound, through: days.upperBound, by: size).map {
                Bin(days: $0...min(days.upperBound, $0 + size - 1))
            }
        }
    }

    /// Edge to edge: an area has no width to spare for half a bar.
    var domain: ClosedRange<Double> {
        let first = bins.first?.middle ?? 0, last = bins.last?.middle ?? 0
        return first < last ? first...last : (first - 0.5)...(first + 0.5)
    }
}
