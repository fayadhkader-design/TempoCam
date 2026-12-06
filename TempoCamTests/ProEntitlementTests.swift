import XCTest
@testable import TempoCam

@MainActor
final class ProEntitlementTests: XCTestCase {
    func testFreeTierPieceLimitAndWatermarkRules() {
        let manager = ProEntitlementManager()
        XCTAssertFalse(manager.isPro)
        XCTAssertTrue(manager.shouldWatermarkExports)
        XCTAssertTrue(manager.canCreatePiece(currentActiveCount: 0))
        XCTAssertFalse(manager.canCreatePiece(currentActiveCount: 1))
    }

    func testPlanOptionsMatchStoreKitIdentifiers() {
        XCTAssertEqual(ProPlanOption.annual.productID, AppConstants.StoreKit.annualProductID)
        XCTAssertEqual(ProPlanOption.monthly.productID, AppConstants.StoreKit.monthlyProductID)
        XCTAssertEqual(ProPlanOption.annual.fallbackPrice, "$19.99/yr")
        XCTAssertEqual(ProPlanOption.monthly.fallbackPrice, "$2.99/mo")
    }
}
