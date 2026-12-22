import AnkiSync
import Foundation
import Testing

@Suite struct SyncErrorTests {
    @Test(arguments: [nil, "/copy.apkg"])
    func aFailedMergeNamesTheStepTheReasonAndTheCopy(_ backupPath: String?) {
        let texts = MergeStep.allCases.map {
            SyncError.mergeFailed($0, reason: "The network went away.", backupPath: backupPath).localizedDescription
        }
        #expect(Set(texts).count == MergeStep.allCases.count)
        for text in texts {
            #expect(text.components(separatedBy: "\n").count == (backupPath == nil ? 2 : 3))
            #expect(text.contains("The network went away."))
        }
    }

    /// Without the module's own catalog every language would show English.
    @Test func theTextIsTranslated() throws {
        let bundle = try #require(Bundle.allBundles.lazy.compactMap {
            $0.url(forResource: "AnkiBridge_AnkiSync", withExtension: "bundle")
        }.compactMap(Bundle.init(url:)).first)
        let japanese = try #require(bundle.path(forResource: "ja", ofType: "lproj").flatMap(Bundle.init(path:)))
        let key = "The username or password is wrong."
        #expect(japanese.localizedString(forKey: key, value: nil, table: nil) != key)
    }
}
