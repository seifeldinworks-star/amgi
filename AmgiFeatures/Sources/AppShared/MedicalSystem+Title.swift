//
//  MedicalSystem+Title.swift
//  AppShared
//

package import AnkiKit
import Foundation
import Theme
package import UI

package extension MedicalSystem {
    var title: String {
        switch self {
        case .cardiovascular: L("Cardiovascular")
        case .respiratory: L("Respiratory")
        case .renal: L("Renal & Urinary")
        case .gastrointestinal: L("Gastrointestinal")
        case .endocrine: L("Endocrine")
        case .reproductive: L("Reproductive & Pregnancy")
        case .hematology: L("Hematology & Oncology")
        case .musculoskeletal: L("Musculoskeletal & Rheumatology")
        case .dermatology: L("Dermatology")
        case .neurology: L("Neurology")
        case .psychiatry: L("Psychiatry")
        case .eyesEarsNoseThroat: L("Eyes, Ears, Nose & Throat")
        case .microbiology: L("Microbiology & Infections")
        case .immunology: L("Immunology")
        case .biochemistry: L("Biochemistry & Genetics")
        case .pharmacology: L("Pharmacology")
        case .pathology: L("General Pathology")
        case .publicHealth: L("Biostatistics & Ethics")
        case .emergency: L("Emergency & Toxicology")
        case .surgery: L("Surgery")
        case .pediatrics: L("Pediatrics")
        case .anatomy: L("Anatomy & Embryology")
        case .physiology: L("Physiology")
        }
    }

    /// The picture of the system in full colour.
    var icon: AmgiIcon {
        switch self {
        case .cardiovascular: .heart
        case .respiratory: .lungs
        case .renal: .kidney
        case .gastrointestinal: .stomach
        case .endocrine: .thyroid
        case .reproductive: .uterus
        case .hematology: .blood
        case .musculoskeletal: .bone
        case .dermatology: .skin
        case .neurology: .neuron
        case .psychiatry: .mind
        case .eyesEarsNoseThroat: .eye
        case .microbiology: .virus
        case .immunology: .antibody
        case .biochemistry: .dna
        case .pharmacology: .capsule
        case .pathology: .microscope
        case .publicHealth: .distribution
        case .emergency: .siren
        case .surgery: .scalpel
        case .pediatrics: .teddy
        case .anatomy: .skull
        case .physiology: .heartbeat
        }
    }

    /// For menus and tags, which draw in one colour.
    var symbol: String {
        switch self {
        case .cardiovascular: "heart.fill"
        case .respiratory: "lungs.fill"
        case .renal: "drop.fill"
        case .gastrointestinal: "fork.knife"
        case .endocrine: "bolt.heart.fill"
        case .reproductive: "figure.and.child.holdinghands"
        case .hematology: "drop.triangle.fill"
        case .musculoskeletal: "figure.walk"
        case .dermatology: "hand.raised.fill"
        case .neurology: "brain.fill"
        case .psychiatry: "brain.head.profile.fill"
        case .eyesEarsNoseThroat: "eye.fill"
        case .microbiology: "microbe.fill"
        case .immunology: "shield.lefthalf.filled"
        case .biochemistry: "atom"
        case .pharmacology: "pills.fill"
        case .pathology: "cross.vial.fill"
        case .publicHealth: "chart.bar.xaxis"
        case .emergency: "cross.case.fill"
        case .surgery: "scissors"
        case .pediatrics: "figure.child"
        case .anatomy: "figure.arms.open"
        case .physiology: "waveform.path.ecg"
        }
    }
}

package extension MedicalTrack {
    var title: String {
        switch self {
        case .usmle: L("USMLE")
        case .general: L("General Medicine")
        }
    }
}
