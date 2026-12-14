import XCTest
@testable import AppLogic

final class PhotosFollowScanTests: StoreTestCase {
    let danish = "Blå stue – kælder æøå v1.2.db"

    // MARK: Renamed in the Library

    func testARenamedScanKeepsItsPhotos() throws {
        let id = try makeSession(for: "Kitchen.db", photos: 2)
        try store.databaseMoved(from: "Kitchen.db", to: danish)
        XCTAssertEqual(try sessions(naming: danish).map(\.folder), [id])
        XCTAssertTrue(try sessions(naming: "Kitchen.db").isEmpty)
        XCTAssertEqual(store.attachSession(for: danish), id)
        XCTAssertEqual(store.currentPhotoCount(), 2)
    }

    /// A session can be left naming a file that is gone (the file was removed outside the app). When
    /// another scan takes that name, the left-behind session gives the name up: its photos stay on
    /// disk, attached to no scan, and nothing is deleted.
    func testMovingOntoANameALeftBehindSessionClaimsReleasesThatClaim() throws {
        let moved = try makeSession(for: "A.db", photos: 1)
        let leftBehind = try makeSession(for: "B.db", photos: 3)
        try store.databaseMoved(from: "A.db", to: "B.db")
        XCTAssertEqual(try sessions(naming: "B.db").map(\.folder), [moved])
        let other = try XCTUnwrap(try sessionsOnDisk().first { $0.folder == leftBehind })
        XCTAssertNil(other.json.dbFilename)
        XCTAssertEqual(store.photos(in: leftBehind).count, 3)
        XCTAssertEqual(store.attachSession(for: "B.db"), moved)
    }

    func testMovingAScanWithoutPhotosAlsoReleasesALeftBehindClaim() throws {
        let leftBehind = try makeSession(for: "B.db", photos: 3)
        try store.databaseMoved(from: "A.db", to: "B.db")
        XCTAssertTrue(try sessions(naming: "B.db").isEmpty)
        XCTAssertEqual(try sessionsOnDisk().map(\.folder), [leftBehind])
        XCTAssertEqual(store.photos(in: leftBehind).count, 3)
    }

    func testMovingToTheSameNameChangesNothing() throws {
        let id = try makeSession(for: "A.db", photos: 1)
        try store.databaseMoved(from: "A.db", to: "A.db")
        XCTAssertEqual(try sessions(naming: "A.db").map(\.folder), [id])
        XCTAssertEqual(store.photos(in: id).count, 1)
    }

    // MARK: Recovered after a crash

    /// The app was relaunched, so no session is current when the recovered file gets its name.
    /// The next new scan wipes the temporary database's sessions; the recovered scan's photos must survive it.
    func testARecoveredScanKeepsItsPhotosAcrossARelaunchAndTheNextNewScan() throws {
        let id = try store.startNewSession(dbFilename: "rtabmap.tmp.db", appVersion: "test")
        try addPhoto()
        let relaunched = ManualPhotoStore(documentsDirectory: docs)
        try relaunched.databaseMoved(from: "rtabmap.tmp.db", to: "261125-101500.db")
        _ = try relaunched.startNewSession(dbFilename: "rtabmap.tmp.db", appVersion: "test")
        XCTAssertEqual(relaunched.attachSession(for: "261125-101500.db"), id)
        XCTAssertEqual(relaunched.currentPhotoCount(), 1)
    }

    // MARK: Lost by a save that could not write it

    /// A scan held in memory that never had a file is gone when its save could not write it. Its photos
    /// must survive the next new scan, which wipes the temporary database's sessions.
    func testALostScansPhotosSurviveTheNextNewScan() throws {
        let id = try store.startNewSession(dbFilename: "rtabmap.tmp.db", appVersion: "test")
        try addPhoto()
        try store.databaseLost("rtabmap.tmp.db")
        XCTAssertNil(store.currentSessionId, "the lost scan's session must not take another scan's photos")
        _ = try store.startNewSession(dbFilename: "rtabmap.tmp.db", appVersion: "test")
        let kept = try XCTUnwrap(try sessionsOnDisk().first { $0.folder == id })
        XCTAssertNil(kept.json.dbFilename)
        XCTAssertEqual(store.photos(in: id).count, 1)
    }

    func testLosingAScanLeavesOtherScansSessionsAsTheyAre() throws {
        let other = try makeSession(for: "Kitchen.db", photos: 2)
        _ = try store.startNewSession(dbFilename: "rtabmap.tmp.db", appVersion: "test")
        try store.databaseLost("rtabmap.tmp.db")
        XCTAssertEqual(try sessions(naming: "Kitchen.db").map(\.folder), [other])
        XCTAssertEqual(store.photos(in: other).count, 2)
    }

    // MARK: Two sessions naming one file, left behind by earlier versions

    func testAttachPicksTheNewestOfTwoSessionsNamingOneFile() throws {
        try writeSession(id: "OLDER", dbFilename: "A.db", createdAt: Date(timeIntervalSince1970: 1_000))
        try writeSession(id: "NEWER", dbFilename: "A.db", createdAt: Date(timeIntervalSince1970: 2_000))
        XCTAssertEqual(store.attachSession(for: "A.db"), "NEWER")
    }

    func testAttachSettlesEqualDatesByTheSmallerId() throws {
        try writeSession(id: "BBBB", dbFilename: "A.db", createdAt: Date(timeIntervalSince1970: 1_000))
        try writeSession(id: "AAAA", dbFilename: "A.db", createdAt: Date(timeIntervalSince1970: 1_000))
        XCTAssertEqual(store.attachSession(for: "A.db"), "AAAA")
    }

    // MARK: Saved

    func testSavingANewScanOverAnExistingOneLeavesOneSession() throws {
        let old = try makeSession(for: "Kitchen.db", photos: 3)
        let new = try store.startNewSession(dbFilename: "rtabmap.tmp.db", appVersion: "test")
        try addPhoto()
        touch("Kitchen.db")
        try store.recordSavedDB(filename: "Kitchen.db", previous: nil, overwroteExisting: true)
        XCTAssertEqual(try sessions(naming: "Kitchen.db").map(\.folder), [new])
        XCTAssertFalse(try sessionsOnDisk().map(\.folder).contains(old))
        XCTAssertEqual(store.currentPhotoCount(), 1)
    }

    /// No file had the name, so the user was never asked to overwrite anything: a session left naming
    /// that file is not deleted. It gives the name up, and the saved scan's session is the only one naming it.
    func testSavingUnderANameNoFileHadReleasesALeftBehindClaimAndDeletesNothing() throws {
        try writeSession(id: "LEFT-BEHIND", dbFilename: "Kitchen.db", createdAt: Date(timeIntervalSince1970: 1_000))
        let new = try store.startNewSession(dbFilename: "rtabmap.tmp.db", appVersion: "test")
        try addPhoto()
        touch("Kitchen.db")                             // the save wrote the file
        try store.recordSavedDB(filename: "Kitchen.db", previous: nil)
        XCTAssertEqual(try sessions(naming: "Kitchen.db").map(\.folder), [new])
        XCTAssertEqual(Set(try sessionsOnDisk().map(\.folder)), ["LEFT-BEHIND", new])
        XCTAssertNil(try XCTUnwrap(try sessionsOnDisk().first { $0.folder == "LEFT-BEHIND" }).json.dbFilename)
        XCTAssertEqual(store.currentPhotoCount(), 1)
    }

    /// The session of the saved scan is re-pointed before anything is deleted, so a deletion that
    /// fails cannot leave the saved scan's photos under the temporary name.
    func testAFailingDeletionStillLeavesTheSavedScanWithItsPhotos() throws {
        try makeSession(for: "Kitchen.db", photos: 3)
        let new = try store.startNewSession(dbFilename: "rtabmap.tmp.db", appVersion: "test")
        try addPhoto()
        touch("Kitchen.db")
        let root = docs.appendingPathComponent("ManualPhotos")
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: root.path)   // session folders cannot be removed
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.path) }

        XCTAssertThrowsError(try store.recordSavedDB(filename: "Kitchen.db", previous: nil, overwroteExisting: true))
        XCTAssertTrue(try sessions(naming: "Kitchen.db").map(\.folder).contains(new))
        XCTAssertTrue(try sessions(naming: "rtabmap.tmp.db").isEmpty)
        XCTAssertEqual(store.photos(in: new).count, 1)
    }

    /// An opened scan saved under a new name while its own file stays: both scans keep the photos.
    func testSavingAnOpenedScanUnderANewNameKeepsPhotosOnBoth() throws {
        let original = try makeSession(for: "Kitchen.db", photos: 2)
        touch("Kitchen.db")
        _ = store.attachSession(for: "Kitchen.db")
        touch(danish)                                   // the save wrote the new file
        try store.recordSavedDB(filename: danish, previous: "Kitchen.db")

        XCTAssertEqual(try sessions(naming: "Kitchen.db").map(\.folder), [original])
        XCTAssertEqual(store.photos(in: original).count, 2)
        let copies = try sessions(naming: danish)
        XCTAssertEqual(copies.count, 1)
        XCTAssertNotEqual(copies[0].folder, original)
        XCTAssertEqual(copies[0].json.sessionId, copies[0].folder)
        XCTAssertEqual(store.currentSessionId, copies[0].folder)
        XCTAssertEqual(store.currentPhotoCount(), 2)

        try addPhoto()                                  // from now on photos belong to the new scan only
        XCTAssertEqual(store.currentPhotoCount(), 3)
        XCTAssertEqual(store.photos(in: original).count, 2)
    }

    /// A scan saved once and then saved again under another name: the scanner renames the file,
    /// so the earlier name is gone and the session moves.
    func testSavingUnderANewNameWhenTheOldFileIsGoneMovesTheSession() throws {
        let id = try makeSession(for: "A.db", photos: 1)
        _ = store.attachSession(for: "A.db")
        touch("B.db")                                   // A.db does not exist
        try store.recordSavedDB(filename: "B.db", previous: "A.db")
        XCTAssertEqual(try sessionsOnDisk().map(\.folder), [id])
        XCTAssertEqual(try sessions(naming: "B.db").map(\.folder), [id])
    }

    func testSavingUnderTheSameNameKeepsTheSession() throws {
        let id = try makeSession(for: "A.db", photos: 1)
        touch("A.db")
        _ = store.attachSession(for: "A.db")
        try store.recordSavedDB(filename: "A.db", previous: "A.db")
        XCTAssertEqual(try sessionsOnDisk().map(\.folder), [id])
        XCTAssertEqual(store.currentPhotoCount(), 1)
    }

    /// A scan saved under its own name replaces only itself, so no session is deleted,
    /// whatever else names the file.
    func testSavingAScanUnderItsOwnNameNeverDeletesASession() throws {
        let own = try makeSession(for: "A.db", photos: 1)
        try writeSession(id: "OTHER", dbFilename: "A.db", createdAt: Date(timeIntervalSince1970: 1_000))
        touch("A.db")
        XCTAssertEqual(store.attachSession(for: "A.db"), own)
        try store.recordSavedDB(filename: "A.db", previous: "A.db", overwroteExisting: true)
        XCTAssertEqual(Set(try sessions(naming: "A.db").map(\.folder)), [own, "OTHER"])
        XCTAssertEqual(store.currentSessionId, own)
        XCTAssertEqual(store.photos(in: own).count, 1)
    }

    func testSavingOverAScanWithPhotosWhenNoSessionIsCurrentDropsTheOldSession() throws {
        try makeSession(for: "Kitchen.db", photos: 3)
        touch("Kitchen.db")
        try store.recordSavedDB(filename: "Kitchen.db", previous: nil, overwroteExisting: true)
        XCTAssertTrue(try sessionsOnDisk().isEmpty)
    }

    // MARK: The earlier name, when the caller does not give it

    /// The caller can lose track of the name a scan had. The current session still knows it.
    func testTheCurrentSessionSuppliesTheEarlierNameWhenTheCallerDoesNot() throws {
        let original = try makeSession(for: "A.db", photos: 2)
        touch("A.db")
        _ = store.attachSession(for: "A.db")
        touch("B.db")                                   // the save wrote a second file
        try store.recordSavedDB(filename: "B.db", previous: nil)
        XCTAssertEqual(try sessions(naming: "A.db").map(\.folder), [original])
        XCTAssertEqual(store.photos(in: original).count, 2)
        XCTAssertEqual(try sessions(naming: "B.db").count, 1)
        XCTAssertNotEqual(store.currentSessionId, original)
        XCTAssertEqual(store.currentPhotoCount(), 2)
    }

    func testASaveUnderTheScansOwnNameIsRecognisedWithoutTheCallerSayingSo() throws {
        let own = try makeSession(for: "A.db", photos: 1)
        try writeSession(id: "OTHER", dbFilename: "A.db", createdAt: Date(timeIntervalSince1970: 1_000))
        touch("A.db")
        XCTAssertEqual(store.attachSession(for: "A.db"), own)
        try store.recordSavedDB(filename: "A.db", previous: nil, overwroteExisting: true)
        XCTAssertEqual(Set(try sessions(naming: "A.db").map(\.folder)), [own, "OTHER"])
        XCTAssertEqual(store.currentSessionId, own)
    }

    func testAFailedStartLeavesNoSessionCurrent() throws {
        try makeSession(for: "A.db", photos: 1)
        _ = store.attachSession(for: "A.db")
        let root = docs.appendingPathComponent("ManualPhotos")
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: root.path)   // no folder can be made
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.path) }

        XCTAssertThrowsError(try store.startNewSession(dbFilename: "rtabmap.tmp.db", appVersion: "test"))
        XCTAssertNil(store.currentSessionId)
    }

    // MARK: An opened scan saved over another scan

    func testSavingAnOpenedScanOverAnotherScanReplacesThatScansPhotos() throws {
        let original = try makeSession(for: "A.db", photos: 2)
        let replaced = try makeSession(for: "B.db", photos: 3)
        touch("A.db")
        touch("B.db")
        _ = store.attachSession(for: "A.db")
        try store.recordSavedDB(filename: "B.db", previous: "A.db", overwroteExisting: true)
        XCTAssertFalse(try sessionsOnDisk().map(\.folder).contains(replaced))
        XCTAssertEqual(try sessions(naming: "A.db").map(\.folder), [original])
        XCTAssertEqual(store.photos(in: original).count, 2)
        let copies = try sessions(naming: "B.db")
        XCTAssertEqual(copies.count, 1)
        XCTAssertEqual(store.currentSessionId, copies[0].folder)
        XCTAssertEqual(store.currentPhotoCount(), 2)
    }

    func testACopyThatFailsLeavesNoHalfMadeSession() throws {
        let original = try makeSession(for: "A.db", photos: 2)
        touch("A.db")
        _ = store.attachSession(for: "A.db")
        touch("B.db")
        let photo = try XCTUnwrap(store.currentPhotos().first).jpegURL
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: photo.path)   // cannot be read, so cannot be copied
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: photo.path) }

        XCTAssertThrowsError(try store.recordSavedDB(filename: "B.db", previous: "A.db"))
        XCTAssertEqual(try sessionsOnDisk().map(\.folder), [original])
        XCTAssertEqual(store.currentSessionId, original)
    }
}
