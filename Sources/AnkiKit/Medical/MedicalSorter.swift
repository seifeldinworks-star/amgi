//
//  MedicalSorter.swift
//  AnkiKit
//

import Foundation

/// Finds the medical systems a note serves, from its tags or else its deck.
///
/// The tags of the AnKing decks name the chapter of every resource a note is
/// covered in. Each resource has one vote, First Aid two, so one odd filing
/// does not move a card. Measured without the tags where AnKing names the
/// system itself, the first organ system is right for 95% of 13,918 notes.
///
/// Remembers the words it has read: use one sorter for many notes.
public struct MedicalSorter {
    /// A subject inside a system, as First Aid or AnKing name it.
    public struct Topic: Hashable, Sendable {
        public let name: String
        public let systems: Set<MedicalSystem>

        public init(name: String, systems: Set<MedicalSystem>) {
            self.name = name
            self.systems = systems
        }
    }

    public struct Result: Equatable, Sendable {
        /// The one that says most about the note first.
        public var systems: [MedicalSystem] = []
        public var topics: [Topic] = []
    }

    /// What the names of chapters and decks say.
    private var known: [Name: Hits] = [:]
    private var skips: [String: Bool] = [:]

    public init() {}

    // MARK: - One note

    public mutating func sort(tags: [String], deckName: String?) -> Result {
        sort(tags.compactMap { read($0) }, deckName: deckName)
    }

    /// The same for tags that were read before, which many notes share.
    public mutating func sort(_ tags: some Sequence<Meaning>, deckName: String?) -> Result {
        var presets: [MedicalSystem] = []
        var named: [MedicalSystem] = []
        var votes: [String: Votes] = [:]
        var topics: [Topic] = []
        var book = Int.max
        for meaning in tags {
            if let topic = meaning.topic, meaning.book <= book {
                // One book is enough: the next names the same things again.
                if meaning.book < book { topics = [] }
                book = meaning.book
                if !topics.contains(topic) { topics.append(topic) }
            }
            switch meaning.source {
            case .preset: presets += meaning.organs
            case .anKing: named += meaning.organs + meaning.subjects
            case .resource(let name, let weight):
                votes[name, default: Votes(weight: weight)].add(meaning)
            }
        }

        let counted = Tally(votes.values)
        var systems = presets + named + counted.served
        if systems.isEmpty, let best = counted.best { systems = [best] }
        if systems.isEmpty, let deckName {
            let hits = hits(in: deckName, isChapter: false)
            systems = hits.organs + hits.subjects
            if topics.isEmpty, !systems.isEmpty {
                topics = [Topic(name: Self.topicName(ofDeck: deckName), systems: Set(systems))]
            }
        }
        var seen: Set<MedicalSystem> = []
        return Result(systems: systems.filter { seen.insert($0).inserted }, topics: topics)
    }

    // MARK: - Votes

    private struct Votes {
        let weight: Double
        var organs: [MedicalSystem: Double] = [:]
        var subjects: Set<MedicalSystem> = []

        mutating func add(_ meaning: Meaning) {
            for organ in meaning.organs { organs[organ, default: 0] += 1 / Double(meaning.organs.count) }
            subjects.formUnion(meaning.subjects)
        }
    }

    private struct Tally {
        private var organs: [MedicalSystem: Double] = [:]
        private var subjects: [MedicalSystem: Double] = [:]
        private var all = 0.0

        init(_ votes: some Sequence<Votes>) {
            for vote in votes where !vote.organs.isEmpty || !vote.subjects.isEmpty {
                all += vote.weight
                let tags = vote.organs.values.reduce(0, +)
                for (organ, count) in vote.organs { organs[organ, default: 0] += vote.weight * count / tags }
                for subject in vote.subjects { subjects[subject, default: 0] += vote.weight }
            }
            // The order of the additions changes the last digits, and with
            // them the systems of a card on the line.
            organs = organs.mapValues(Self.rounded)
            subjects = subjects.mapValues(Self.rounded)
        }

        private static func rounded(_ votes: Double) -> Double { (votes * 10_000).rounded() / 10_000 }

        /// A single resource often files a card somewhere odd, so a system needs
        /// many of the votes, or two of them. Nearly every chapter of an organ
        /// has a part on its subjects, which therefore need a few more.
        var served: [MedicalSystem] {
            func ranked(_ votes: [MedicalSystem: Double], atLeast share: Double) -> [MedicalSystem] {
                Self.ranked(votes.filter {
                    $0.value >= Self.rounded(0.4 * all) || $0.value >= 1.5 && $0.value >= Self.rounded(share * all)
                })
            }
            return ranked(organs, atLeast: 0.2) + ranked(subjects, atLeast: 0.3)
        }

        var best: MedicalSystem? { Self.ranked(organs).first }

        private static func ranked(_ votes: [MedicalSystem: Double]) -> [MedicalSystem] {
            MedicalSystem.allCases.filter { votes[$0] != nil }
                .enumerated()
                .sorted { (-votes[$0.element]!, $0.offset) < (-votes[$1.element]!, $1.offset) }
                .map(\.element)
        }
    }

    // MARK: - One tag

    /// What one tag says about its notes.
    public struct Meaning: Sendable {
        fileprivate enum Source { case preset, anKing, resource(String, weight: Double) }

        fileprivate let source: Source
        fileprivate var organs: [MedicalSystem] = []
        fileprivate var subjects: [MedicalSystem] = []
        fileprivate var topic: Topic?
        /// The place of the book that names the topic among the others.
        fileprivate var book = 0
    }

    /// Lists of questions, exams and editions, whose names say nothing.
    private static let skipped = [
        "uworld", "uwsa", "amboss", "nbme", "usmlerx", "combank", "comlex", "cms", "yield", "original", "other",
        "resources by", "removed",
    ].map { " \($0)" }

    private mutating func isSkipped(_ resource: String) -> Bool {
        if let known = skips[resource] { return known }
        let skips = Self.skipped.contains(where: Self.spell(resource).contains)
        self.skips[resource] = skips
        return skips
    }

    /// Nil when the tag tells nothing about medicine.
    public mutating func read(_ tag: String) -> Meaning? {
        let parts = tag.components(separatedBy: DeckName.separator)
        if let preset = MedicalSystem.preset(in: parts) { return Meaning(source: .preset, organs: [preset]) }
        guard parts[0] != "#Amgi", !parts[0].hasPrefix("#AK_Other") else { return nil }

        let isAnKing = parts[0].hasPrefix("#AK_Step")
        guard !isAnKing || parts.count > 2 else { return nil }
        let chapters = Array((isAnKing ? parts.dropFirst() : parts[...]).prefix(isAnKing ? 3 : 4))
        guard !isSkipped(chapters[0]) else { return nil }

        // The first name that tells: a part deeper down only mentions others.
        // The books keep eyes and skin inside neurology and the muscles, though.
        var organs: [MedicalSystem] = [], subjects: [MedicalSystem] = []
        let isAnKingSystem = isAnKing && parts[1] == "^Systems"
        for chapter in chapters {
            let hits = hits(in: chapter, isChapter: isAnKing)
            let found = hits.organs
            if organs.isEmpty {
                organs = found
            } else if found == [.eyesEarsNoseThroat] || found == [.dermatology], !organs.contains(found[0]) {
                organs = isAnKingSystem ? organs + found : found
            }
            for subject in hits.subjects where !subjects.contains(subject) {
                subjects.append(subject)
            }
        }
        if isAnKing, Self.generalPathology.contains(where: tag.contains) { subjects.append(.pathology) }

        if isAnKingSystem {
            // "Cardio::Pharmacology" and the like leave it to the resources.
            subjects.removeAll { ![.biochemistry, .immunology, .publicHealth].contains($0) }
        }
        guard !organs.isEmpty || !subjects.isEmpty else { return nil }
        let name = isAnKing ? parts[0] + parts[1] : ""
        var meaning = Meaning(
            source: isAnKingSystem ? .anKing : .resource(name, weight: isAnKing && parts[1] == "#FirstAid" ? 2 : 1),
            organs: organs, subjects: subjects
        )
        if let (topic, book) = Self.topic(of: parts) {
            meaning.topic = Topic(name: topic, systems: Set(organs + subjects))
            meaning.book = book
        }
        return meaning
    }

    /// The other resources call the diseases of every organ "Pathology".
    private static let generalPathology = ["#FirstAid::04_", "#B&B::18_", "#Bootcamp::Pathology"]

    // MARK: - Topics

    /// The topic a tag names, with the place of its book: the Step 1 First Aid
    /// comes first, because it has the most topics.
    private static func topic(of parts: [String]) -> (name: String, book: Int)? {
        guard parts[0].hasPrefix("#AK_Step") else { return nil }
        let (depth, book): (Int, Int)
        switch parts[1] {
        // Chapter, section and topic; the others have no sections.
        case "#FirstAid" where parts[0].contains("Step1"): (depth, book) = (4, 0)
        case "#FirstAid": (depth, book) = (3, 1)
        case "#Subjects": (depth, book) = (3, 2)
        case "^Systems": (depth, book) = (3, 3)
        default: return nil
        }
        guard parts.count > depth else { return nil }
        let name = readable(parts[depth])
        guard !name.isEmpty else { return nil }
        // Parts of every system, and piles nobody sorted.
        let isGeneral = ["pathology", "physiology", "pharm", "anatomy", "embryology", "unorganized", "misc"]
            .contains { name.lowercased().hasPrefix($0) } || name.lowercased().hasSuffix("adds")
        return isGeneral ? nil : (name, book)
    }

    /// "11_Heart_murmurs" is "Heart murmurs". First Aid has a page of drug
    /// reactions for every system, "Drug_reactions-hematologic".
    private static func readable(_ part: String) -> String {
        let name = part.drop { !$0.isLetter && $0 != "(" }.replacingOccurrences(of: "_", with: " ")
        let reactions = "Drug reactions"
        if name.hasPrefix(reactions) {
            let rest = name.dropFirst(reactions.count).drop { $0 == " " }
            let system = rest.drop { !$0.isLetter }
            if let dash = rest.first, "-–—".contains(dash), !system.isEmpty { return "\(reactions): \(system)" }
        }
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    /// "Mehlman::Pharm - Cardio - Mixed HY drugs" is "Mixed HY drugs".
    private static func topicName(ofDeck name: String) -> String {
        let deck = DeckName.last(name)
        return deck.components(separatedBy: " - ").last?.trimmingPrefix("*").trimmingCharacters(in: .whitespaces) ?? deck
    }

    // MARK: - Words

    private struct Words {
        /// The beginnings of words that tell anywhere, even in the name of a deck.
        var sure: [String]
        /// The ones that tell only in the chapters of a medical resource.
        var chapters: [String]

        init(_ sure: String, chapters: String) {
            self.sure = sure.split(separator: ",").map { " \($0)" }
            self.chapters = chapters.split(separator: ",").map { " \($0)" }
        }
    }

    /// A word that ends in a space here has to be the whole word.
    private static let organWords: [(MedicalSystem, Words)] = [
        (.cardiovascular, Words("cardi,vascul,ecg ,ekg ", chapters: "arrhythm")),
        (.respiratory, Words("pulm,respir", chapters: "arterial blood g")),
        (.renal, Words("renal,nephro,urolog,genitourin", chapters: "urin,kidney,electrolyte,gu ")),
        (.gastrointestinal, Words("gastro,gi ,hepat", chapters: "biliar,pancrea")),
        (.endocrine, Words("endocr,endo ", chapters: "")),
        (.reproductive, Words(
            "repro,obstet,obgyn,ob gyn,gyn",
            chapters: "women,female,male ,breast,pregnan,prenatal,postpartum,family planning,labor"
        )),
        (.hematology, Words(
            "hemat,heme ,haemat,onco", chapters: "hemost,blood ,rbc ,wbc ,myeloid,antineo,coag"
        )),
        (.musculoskeletal, Words("muscul,msk ,rheum,orthop", chapters: "extremit")),
        (.dermatology, Words("derm", chapters: "")),
        (.neurology, Words("neuro", chapters: "csf ")),
        (.psychiatry, Words("psych", chapters: "behav")),
        (.eyesEarsNoseThroat, Words("ophthal,eent ,otolaryn", chapters: "eye ,eyes ")),
    ]

    private static let subjectWords: [(MedicalSystem, Words)] = [
        (.microbiology, Words(
            "microb,micro ,infectious", chapters: "infect,antimicrob,bacter,virus,viral,parasit,fung,antibiot"
        )),
        (.immunology, Words("immunol", chapters: "immun")),
        (.biochemistry, Words("biochem,genetics", chapters: "genetic,cell ,cellular,molec,metabol,vitamin")),
        (.pharmacology, Words("pharm", chapters: "drugs,antineopl")),
        (.pathology, Words("gen path,general path", chapters: "neoplasia,inflammation,growth adapt")),
        (.publicHealth, Words("biostat,epidemiol", chapters: "epidemi,public health,health sys,social sci,ethic")),
        (.emergency, Words("emergency,acls ,bls ,toxicol", chapters: "em ,trauma,toxic")),
        (.surgery, Words("surgery", chapters: "surg")),
        (.pediatrics, Words("pediat,paediat", chapters: "peds ,neona")),
        (.anatomy, Words("anatomy,embryol", chapters: "anatom,embryo")),
        (.physiology, Words("physiology", chapters: "physiol")),
    ]

    private struct Name: Hashable {
        let text: String
        /// Whether it is a chapter of a medical resource.
        let isChapter: Bool
    }

    private struct Hits {
        var organs: [MedicalSystem]
        var subjects: [MedicalSystem]
    }

    private mutating func hits(in text: String, isChapter: Bool) -> Hits {
        let name = Name(text: text, isChapter: isChapter)
        if let known = known[name] { return known }
        let spelled = Self.spell(text)
        func hits(_ words: [(MedicalSystem, Words)]) -> [MedicalSystem] {
            words.filter {
                $0.1.sure.contains(where: spelled.contains) || isChapter && $0.1.chapters.contains(where: spelled.contains)
            }
            .map(\.0)
        }
        let hits = Hits(organs: hits(Self.organWords), subjects: hits(Self.subjectWords))
        known[name] = hits
        return hits
    }

    /// "05_SketchyMicro" is " sketchy micro ", so that "urolog" does not find
    /// "neurology".
    private static func spell(_ name: String) -> String {
        var words = " "
        var isAfterSmallLetter = false
        for character in name.unicodeScalars {
            let isLetter = character.properties.isAlphabetic
            if isLetter, !(isAfterSmallLetter && character.properties.isUppercase) {
                words.unicodeScalars.append(character)
            } else if isLetter {
                words += " \(character)"
            } else if words.last != " " {
                words += " "
            }
            isAfterSmallLetter = character.properties.isLowercase
        }
        if words.last != " " { words += " " }
        return words.lowercased()
    }
}
