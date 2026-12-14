import XCTest
@testable import AppLogic

final class ScanFileNameTests: XCTestCase {
    func testANameWithASlashIsRefused() {
        for fileName in ["Stue/køkken.db", "/Kitchen.db", "../Kitchen.db", "Kitchen/.db"] {
            XCTAssertFalse(ScanFileName.isAllowedForScan(fileName), fileName)
        }
        for fileName in ["Stue/køkken.zip", "../Kitchen.laz"] {
            XCTAssertFalse(ScanFileName.isAllowed(fileName), fileName)
        }
    }

    func testTheScannersWorkingDatabasesAreRefusedAsScans() {
        for fileName in ["rtabmap.tmp.db", "rtabmap.tmp.recovery.db", "RTABMap.TMP.db", "RTABMAP.TMP.RECOVERY.DB"] {
            XCTAssertFalse(ScanFileName.isAllowedForScan(fileName), fileName)
        }
    }

    func testOtherNamesAreAllowed() {
        for fileName in ["Kitchen.db", "Blå stue – kælder æøå v1.2.db", "261125-101500.db", "rtabmap.db",
                         "rtabmap.tmp.db.db", "Stue\\køkken.db"] {
            XCTAssertTrue(ScanFileName.isAllowedForScan(fileName), fileName)
        }
        for fileName in ["Kitchen.zip", "rtabmap.tmp.zip", "261125-101500.laz"] {
            XCTAssertTrue(ScanFileName.isAllowed(fileName), fileName)
        }
    }
}
