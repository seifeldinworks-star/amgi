//
//  MedicalSystem.swift
//  AnkiKit
//

import Foundation

/// A body system or medical subject. A card can serve several: `MedicalSorter`
/// finds out which.
public enum MedicalSystem: String, CaseIterable, Codable, Sendable, Identifiable {
    // The raw value is the last part of a preset tag: changing one orphans the
    // tags that notes already carry.
    case cardiovascular = "Cardiovascular"
    case respiratory = "Respiratory"
    case renal = "Renal"
    case gastrointestinal = "Gastrointestinal"
    case endocrine = "Endocrine"
    case reproductive = "Reproductive"
    case hematology = "Hematology_Oncology"
    case musculoskeletal = "Musculoskeletal"
    case dermatology = "Dermatology"
    case neurology = "Neurology"
    case psychiatry = "Psychiatry"
    case eyesEarsNoseThroat = "Eyes_ENT"

    case microbiology = "Microbiology"
    case immunology = "Immunology"
    case biochemistry = "Biochemistry_Genetics"
    case pharmacology = "Pharmacology"
    case pathology = "General_Pathology"
    case publicHealth = "Biostatistics_Ethics"
    case emergency = "Emergency"
    case surgery = "Surgery"
    case pediatrics = "Pediatrics"
    case anatomy = "Anatomy_Embryology"
    case physiology = "Physiology"

    public var id: String { rawValue }

    public enum Kind: Sendable { case organ, subject }

    public var kind: Kind {
        switch self {
        case .cardiovascular, .respiratory, .renal, .gastrointestinal, .endocrine, .reproductive, .hematology,
             .musculoskeletal, .dermatology, .neurology, .psychiatry, .eyesEarsNoseThroat: .organ
        case .microbiology, .immunology, .biochemistry, .pharmacology, .pathology, .publicHealth, .emergency,
             .surgery, .pediatrics, .anatomy, .physiology: .subject
        }
    }

    /// The one named most often. Of two that are named equally often, the first
    /// in the list above.
    public static func mostCommon(in systems: [MedicalSystem]) -> MedicalSystem? {
        let counts = Dictionary(grouping: systems, by: \.self).mapValues(\.count)
        return allCases.filter { counts[$0] != nil }.max { counts[$0]! < counts[$1]! }
    }

    // MARK: - Preset tags

    /// The tag that puts a note of the user's own into this system.
    public func presetTag(for track: MedicalTrack) -> String {
        "\(Self.presetRoot)::\(track.rawValue)::\(rawValue)"
    }

    /// The system a preset tag names, whichever track it was given in.
    static func preset(in parts: [String]) -> MedicalSystem? {
        parts.count > 2 && parts[0] == presetRoot ? MedicalSystem(rawValue: parts[2]) : nil
    }

    private static let presetRoot = "#Amgi"
}

/// What a card is studied for.
public enum MedicalTrack: String, CaseIterable, Codable, Sendable, Identifiable {
    case usmle = "USMLE"
    case general = "General"

    public var id: String { rawValue }

    /// Everything that is not made for the exam is general medicine. A note with
    /// a preset tag for both is studied for both.
    public static func tracks(tags: some Sequence<MedicalTrack>, deckName: String) -> Set<MedicalTrack> {
        var tracks = Set(tags)
        if ["mehlman", "usmle"].contains(where: deckName.lowercased().contains) { tracks.insert(.usmle) }
        return tracks.isEmpty ? [.general] : tracks
    }

    /// The track a tag puts its notes in.
    public init?(tag: String) {
        if tag.hasPrefix("#AK_Step") || tag.hasPrefix("#Amgi::USMLE::") {
            self = .usmle
        } else if tag.hasPrefix("#Amgi::General::") {
            self = .general
        } else {
            return nil
        }
    }
}
