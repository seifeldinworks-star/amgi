@testable import AnkiSync
import Foundation
import Testing

struct MacPairingTests {
    /// The value comes from Python's `hmac`, which the add-on uses.
    @Test func proofMatchesTheAddOn() {
        let proof = MacPairing.proof(
            code: MacPairing.normalizedCode(" abcd-efgh 2345-6789"), side: "phone",
            fingerprint: String(repeating: "ab", count: 32), "Zoé’s iPhone"
        )
        #expect(proof == "f9323a17da5b2ed226d98fcd09ddc219b79d94a1dbb9f2dde7933b71ef4d28ae")
    }
}
