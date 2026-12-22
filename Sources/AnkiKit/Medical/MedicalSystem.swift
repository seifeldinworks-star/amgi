//
//  MedicalSystem.swift
//  AnkiKit
//

import Foundation

/// A body system or medical subject, read from the tags the AnKing decks use
/// and from deck names such as Mehlman's. A card can belong to several.
///
/// The same patterns sort a whole collection inside the engine (`search`) and
/// one card here (`main`).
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

    public var id: String { rawValue }

    public enum Kind: Sendable { case organ, subject }

    public var kind: Kind {
        switch self {
        case .cardiovascular, .respiratory, .renal, .gastrointestinal, .endocrine, .reproductive, .hematology,
             .musculoskeletal, .dermatology, .neurology, .psychiatry, .eyesEarsNoseThroat: .organ
        case .microbiology, .immunology, .biochemistry, .pharmacology, .pathology, .publicHealth, .emergency,
             .surgery, .pediatrics: .subject
        }
    }

    // MARK: - Patterns

    private struct Signs {
        /// The name under AnKing's own `^Systems`, the best sign there is.
        var anKing: String?
        /// How the chapters of the other resources begin: "07_Cardiovascular".
        var chapters: String?
        /// Parts of deck names, with `*` as in a search.
        var decks: [String]
    }

    private var signs: Signs {
        switch self {
        case .cardiovascular:
            Signs(anKing: "Cardio", chapters: "cardi|vascular|ECG", decks: ["*cardio*", "*ecg*", "*ekg*"])
        case .respiratory:
            Signs(anKing: "Respiratory", chapters: "pulm|respir|arterial_blood_g", decks: ["*pulmon*", "*respir*"])
        case .renal:
            Signs(anKing: "Renal", chapters: "renal|nephro|urolog|urine|GU(:|$)", decks: ["*renal*", "*nephro*", "*urolog*"])
        case .gastrointestinal:
            Signs(anKing: "GI", chapters: "gastro|GI(:|_|$)|hepat|exocrine",
                  decks: ["*gastro*", "GI", "*::GI", "* GI *", "*hepatic*"])
        case .endocrine:
            Signs(anKing: "Endocrine", chapters: "endocr|ENDO(:|$)", decks: ["*endocr*"])
        case .reproductive:
            Signs(anKing: "Reproductive", chapters: "repro|obstet|gyn|obgyn|women|female|male|breast",
                  decks: ["*repro*", "*obgyn*", "*gynec*", "*obstet*"])
        case .hematology:
            Signs(anKing: "HemeOnc",
                  chapters: "hemat|heme|hemost|onco|blood_&|RBC|WBC|myeloid|antineo|coag|complete_b|iron",
                  decks: ["*hemat*", "*heme*", "*oncolog*"])
        case .musculoskeletal:
            Signs(anKing: "Musculoskeletal", chapters: "muscul|MSK|rheum|ortho",
                  decks: ["*muscul*", "*msk*", "*rheum*", "*orthop*"])
        case .dermatology:
            Signs(anKing: "Dermatology", chapters: "derm|skin", decks: ["*dermat*"])
        case .neurology:
            Signs(anKing: "Neuro", chapters: "neuro|CSF", decks: ["*neuro*"])
        case .psychiatry:
            Signs(anKing: "Psych", chapters: "psych|behav", decks: ["*psych*"])
        case .eyesEarsNoseThroat:
            Signs(chapters: "ophthal|EENT", decks: ["*ophthal*"])
        case .microbiology:
            Signs(chapters: "micro|infect|antimicrob|bacter|virus|parasit|fung", decks: ["*micro*", "*infect*"])
        case .immunology:
            Signs(anKing: "Immunology", chapters: "immun", decks: ["*immunol*"])
        case .biochemistry:
            Signs(anKing: "Biochem", chapters: "biochem|genetic|cell|molec|vitamin", decks: ["*biochem*", "*genetic*"])
        case .pharmacology:
            Signs(chapters: "pharm", decks: ["*pharm*"])
        case .pathology:
            // The other resources call the diseases of every organ "Pathology".
            Signs(decks: ["*gen path*", "*patholog*"])
        case .publicHealth:
            Signs(anKing: "Biostats", chapters: "biostat|epidemi|public_h|health_sys",
                  decks: ["*biostat*", "*epidemio*", "*ethics*"])
        case .emergency:
            Signs(chapters: "emerg|EM(:|$)|trauma|toxic|ALS|BLS|PALS|ACLS", decks: ["*acls*", "*emergency*"])
        case .surgery:
            Signs(chapters: "surg", decks: ["*surg*"])
        case .pediatrics:
            Signs(chapters: "pedi|PEDS|neona", decks: ["*pediat*"])
        }
    }

    /// Where a chapter of a resource stands in a tag, up to its number.
    private static let chapter = "^#(AK_Step[0-9]_v[0-9]+::([#!][^:]+::([^:]*_)?|#Sketchy)"
        + "|PANCE::(EOR::)?([^:]*_)?|AK_(BLS/ACLS|Lab_Values)::([^:]+::)?([^:]*_)?)"
    private static let anKingSystems = "[\\^]Systems::"
    private static let presetRoot = "#Amgi"

    /// For this system, whichever track it was given in.
    private var presetPattern: String { "^\(Self.presetRoot)::[^:]+::\(rawValue)(::|$)" }
    private var anKingPattern: String? { signs.anKing.map { "\(Self.anKingSystems)\($0)" } }
    private var chapterPattern: String {
        signs.chapters.map { "\(Self.chapter)(\($0))" } ?? "#(FirstAid::04_|Pathoma::0[123]_|B&B::18_|Bootcamp::Path)"
    }

    // MARK: - A whole collection

    /// The cards of this system, as a search for the engine.
    public var search: String {
        let signs = signs
        var guess = ([Self.regexTerm(chapterPattern)] + signs.decks.map { "\"deck:\($0)\"" }).joined(separator: " OR ")
        // AnKing named the organ systems of these notes itself.
        if kind == .organ, signs.anKing != nil {
            guess = "(-\(Self.regexTerm(Self.anKingSystems)) (\(guess)))"
        }
        let sure = [presetPattern, anKingPattern].compactMap(\.self).map(Self.regexTerm)
        return "(\((sure + [guess]).joined(separator: " OR ")))"
    }

    private static func regexTerm(_ pattern: String) -> String { "\"tag:re:\(pattern)\"" }

    // MARK: - One card

    /// The system that says most about a card, or nil when nothing tells.
    public static func main(tags: [String], deckName: String?) -> MedicalSystem? {
        func first(_ pattern: (MedicalSystem) -> String?) -> MedicalSystem? {
            allCases.first { system in pattern(system).map { count($0, in: tags) > 0 } ?? false }
        }
        if let preset = first(\.presetPattern) { return preset }
        if let anKing = first(\.anKingPattern) { return anKing }

        let votes = allCases.map { (system: $0, count: count($0.chapterPattern, in: tags)) }
        if let most = votes.map(\.count).max(), most > 0 {
            return votes.first { $0.count == most }?.system
        }
        guard let deckName else { return nil }
        return allCases.first { system in
            system.signs.decks.contains { NSPredicate(format: "SELF LIKE[c] %@", $0).evaluate(with: deckName) }
        }
    }

    private static func count(_ pattern: String, in tags: [String]) -> Int {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return 0 }
        return tags.count { regex.firstMatch(in: $0, range: NSRange($0.startIndex..., in: $0)) != nil }
    }

    // MARK: - Preset tags

    /// The tag that puts a note of the user's own into this system.
    public func presetTag(for track: MedicalTrack) -> String {
        "\(Self.presetRoot)::\(track.rawValue)::\(rawValue)"
    }
}

/// What a card is studied for.
public enum MedicalTrack: String, CaseIterable, Codable, Sendable, Identifiable {
    case usmle = "USMLE"
    case general = "General"

    public var id: String { rawValue }

    /// Everything that is not made for the exam is general medicine.
    public var search: String {
        let usmle = "(\"tag:re:^#AK_Step\" OR \"tag:#Amgi::USMLE::*\" OR \"deck:*mehlman*\" OR \"deck:*usmle*\")"
        return switch self {
        case .usmle: usmle
        case .general: "(\"tag:#Amgi::General::*\" OR -\(usmle))"
        }
    }
}
