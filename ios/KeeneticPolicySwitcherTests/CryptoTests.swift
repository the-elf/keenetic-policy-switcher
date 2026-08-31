import Testing
@testable import KeeneticPolicySwitcher

/// Reference values computed independently with Python's hashlib for the
/// same login/realm/password/challenge — the exact same values the Go
/// client's auth_test.go checks against, so both platforms are provably
/// interoperable with the real router:
///
///     md5 = MD5("admin:NDM:secretpass") = 34f8094b3aafb917d4e55b1693f39737
///     sha = SHA256("CHALLENGE1234567890" + md5)
struct CryptoTests {
    @Test
    func computeAuthResponseMatchesReferenceValue() {
        let got = Crypto.computeAuthResponse(
            login: "admin",
            realm: "NDM",
            password: "secretpass",
            challenge: "CHALLENGE1234567890"
        )
        #expect(got == "e01ad9b61efad3536a2f05df9226d7223114117392e690d730285a26e708e5c3")
    }

    @Test
    func differentInputsProduceDifferentHashes() {
        let a = Crypto.computeAuthResponse(login: "admin", realm: "NDM", password: "pass1", challenge: "challengeA")
        let b = Crypto.computeAuthResponse(login: "admin", realm: "NDM", password: "pass2", challenge: "challengeA")
        let c = Crypto.computeAuthResponse(login: "admin", realm: "NDM", password: "pass1", challenge: "challengeB")

        #expect(a != b)
        #expect(a != c)
    }
}
