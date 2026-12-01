import Testing
@testable import Clicker

struct BrandTests {
    @Test func theDemoHasItsOwnIdentity() {
        #expect(TVDevice.demo.brand == .demo)
        #expect(TVDevice.demo.brand.displayName == "Demo")
        #expect(TVDevice.demo.brand.monogram == "D")
        #expect(TVDevice.demo.isDemo)
        #expect(TVDevice.demo.connectionSummary == "Demo")
    }

    @Test func theDemoIsNotInTheBrandPicker() {
        #expect(!TVBrand.selectable.contains(.demo))
    }

    @Test func onlyWiredBrandsClaimADriver() {
        #expect(TVBrand.fireTV.hasDriver)
        #expect(TVBrand.roku.hasDriver)
        #expect(TVBrand.samsung.hasDriver)
        #expect(TVBrand.lg.hasDriver)
        #expect(TVBrand.androidTV.hasDriver)
        #expect(!TVBrand.vizio.hasDriver)
        #expect(!TVBrand.demo.hasDriver)
    }
}
