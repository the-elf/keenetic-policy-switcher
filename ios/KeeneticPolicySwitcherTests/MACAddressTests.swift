import Testing
@testable import KeeneticPolicySwitcher

/// `normalizeMAC`/`isValidMAC` are ports of the Go client's `normalizeMAC`/
/// `validMAC` (net.ParseMAC-backed) — these pin down the two forms Go
/// accepts, and a few forms Go rejects that a looser hex-digit-count check
/// would otherwise let through.
struct MACAddressTests {
    @Test
    func acceptsColonSeparatedForm() {
        #expect(isValidMAC("a4:c3:65:12:34:8f"))
        #expect(normalizeMAC("A4:C3:65:12:34:8F") == "a4:c3:65:12:34:8f")
    }

    @Test
    func acceptsHyphenSeparatedForm() {
        #expect(isValidMAC("a4-c3-65-12-34-8f"))
        #expect(normalizeMAC("A4-C3-65-12-34-8F") == "a4:c3:65:12:34:8f")
    }

    @Test
    func acceptsCiscoDotSeparatedForm() {
        #expect(isValidMAC("a4c3.6512.348f"))
        #expect(normalizeMAC("A4C3.6512.348F") == "a4:c3:65:12:34:8f")
    }

    @Test
    func rejectsBareHexWithNoSeparators() {
        #expect(!isValidMAC("a4c365123489"))
    }

    @Test
    func rejectsMixedSeparators() {
        #expect(!isValidMAC("a4:c365:1234:89"))
        #expect(!isValidMAC("a4:c3-65:12:34:8f"))
    }

    @Test
    func rejectsWrongGrouping() {
        #expect(!isValidMAC("a4:c365:1234:8f")) // 4 groups, not 6
        #expect(!isValidMAC("a4c3.65.348f")) // wrong digits-per-group
    }
}
