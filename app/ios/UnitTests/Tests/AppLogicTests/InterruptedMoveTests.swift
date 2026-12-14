import XCTest
@testable import AppLogic

/// A save and a recovery move the scan file first and tell the store only when they have returned; the app can
/// stop in between (a memory kill while the saved scan is re-opened, a force-quit of a save that looks hung).
final class InterruptedMoveTests: StoreTestCase {
    let tmp = "rtabmap.tmp.db"

    /// A new scan holding one photo, with its temporary database on disk. Returns the session's id.
    private func recordingWithAPhoto() throws -> String {
        touch(tmp)
        let id = try store.startNewSession(dbFilename: tmp, appVersion: "test")
        try addPhoto()
        return id
    }

    /// What the native save or recovery does to the file: a rename, which replaces a file of the new name.
    private func move(_ from: String, to: String) throws {
        let target = docs.appendingPathComponent(to)
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: docs.appendingPathComponent(from), to: target)
    }

    private func session(_ id: String) throws -> SessionJSON {
        try XCTUnwrap(try sessionsOnDisk().first { $0.folder == id }).json
    }

    /// The next launch: a new store, settled before the next new scan makes the temporary database again.
    private func relaunch() throws -> ManualPhotoStore {
        let relaunched = ManualPhotoStore(documentsDirectory: docs)
        try relaunched.settleInterruptedMoves()
        return relaunched
    }

    // MARK: Cut short

    func testASaveCutShortAfterItsMoveKeepsThePhotosWithTheSavedScan() throws {
        let id = try recordingWithAPhoto()
        try store.databaseWillMove(from: tmp, to: "Kitchen.db")
        try move(tmp, to: "Kitchen.db")

        let relaunched = try relaunch()
        touch(tmp)
        _ = try relaunched.startNewSession(dbFilename: tmp, appVersion: "test")
        XCTAssertEqual(relaunched.attachSession(for: "Kitchen.db"), id)
        XCTAssertEqual(relaunched.currentPhotoCount(), 1)
        XCTAssertNil(try session(id).movingTo)
    }

    func testASaveCutShortBeforeItsMoveLeavesThePhotosToTheRecovery() throws {
        let id = try recordingWithAPhoto()
        try store.databaseWillMove(from: tmp, to: "Kitchen.db")

        let relaunched = try relaunch()
        XCTAssertEqual(try session(id).dbFilename, tmp)
        XCTAssertNil(try session(id).movingTo)
        try relaunched.databaseMoved(from: tmp, to: "261214-201500.db")
        XCTAssertEqual(try sessions(naming: "261214-201500.db").map(\.folder), [id])
    }

    func testAMoveMarkedWithoutACurrentSessionIsCompletedToo() throws {
        let id = try recordingWithAPhoto()
        let recovering = ManualPhotoStore(documentsDirectory: docs)     // relaunched: no session is current
        try recovering.databaseWillMove(from: tmp, to: "261214-201500.db")
        try move(tmp, to: "261214-201500.db")

        _ = try relaunch()
        XCTAssertEqual(try sessions(naming: "261214-201500.db").map(\.folder), [id])
        XCTAssertEqual(store.photos(in: id).count, 1)
    }

    /// The saved file replaced an earlier scan of that name, or took a name a session left behind by a file that
    /// is gone still held: those sessions give the name up and keep their photos.
    func testASettledMoveReleasesTheOtherSessionsNamingTheSavedScan() throws {
        touch("Kitchen.db")
        let replaced = try makeSession(for: "Kitchen.db", photos: 2)
        let id = try recordingWithAPhoto()
        try store.databaseWillMove(from: tmp, to: "Kitchen.db")
        try move(tmp, to: "Kitchen.db")

        let relaunched = try relaunch()
        XCTAssertEqual(try sessions(naming: "Kitchen.db").map(\.folder), [id])
        XCTAssertNil(try session(replaced).dbFilename)
        XCTAssertEqual(relaunched.photos(in: replaced).count, 2)
    }

    /// Both files are gone by the next launch (the saved scan was removed outside the scanner): the photos stay,
    /// attached to no scan, and the next new scan does not take them with the temporary database's sessions.
    func testWhenBothFilesAreGoneThePhotosStay() throws {
        let id = try recordingWithAPhoto()
        try store.databaseWillMove(from: tmp, to: "Kitchen.db")
        try FileManager.default.removeItem(at: docs.appendingPathComponent(tmp))

        let relaunched = try relaunch()
        touch(tmp)
        _ = try relaunched.startNewSession(dbFilename: tmp, appVersion: "test")
        XCTAssertEqual(relaunched.photos(in: id).count, 1)
    }

    // MARK: Not a move

    /// A database in memory has no file until its save writes one: there is no move to note.
    func testADatabaseInMemoryIsNotMarked() throws {
        let id = try store.startNewSession(dbFilename: tmp, appVersion: "test")    // no file at tmp
        try addPhoto()
        try store.databaseWillMove(from: tmp, to: "Kitchen.db")
        XCTAssertNil(try session(id).movingTo)
    }

    /// An opened scan, held in memory, saved under a second name: the save writes a new file and the first stays.
    /// A stop leaves the mark; the first file then goes (the user deletes it): the new file is not the one the
    /// mark noted, so the photos do not go to it.
    func testASecondFileWrittenByTheSaveIsNotTakenForTheMovedOne() throws {
        touch("A.db")
        let id = try makeSession(for: "A.db", photos: 1)
        try store.databaseWillMove(from: "A.db", to: "B.db")
        touch("B.db")
        try FileManager.default.removeItem(at: docs.appendingPathComponent("A.db"))

        let relaunched = try relaunch()
        XCTAssertTrue(try sessions(naming: "B.db").isEmpty)
        XCTAssertNil(try session(id).dbFilename)
        XCTAssertNil(try session(id).movingTo)
        XCTAssertEqual(relaunched.photos(in: id).count, 1)
    }

    // MARK: Not settled yet

    /// The scanner's own app can start a new scan in the life a save was recorded without a current session, before
    /// any settling: the session noting the move is kept, and the next launch completes it.
    func testANewScanKeepsASessionThatStillNotesAMove() throws {
        let id = try recordingWithAPhoto()
        try store.databaseWillMove(from: tmp, to: "Kitchen.db")
        try move(tmp, to: "Kitchen.db")
        touch(tmp)
        _ = try store.startNewSession(dbFilename: tmp, appVersion: "test")
        XCTAssertEqual(store.photos(in: id).count, 1)

        _ = try relaunch()
        XCTAssertEqual(try sessions(naming: "Kitchen.db").map(\.folder), [id])
    }

    /// Before any settling, the next scan's save is cut short after its move too: each session goes to its own scan.
    /// The kept session's note is about another file than the temporary database now at its name, and the second
    /// save leaves it as it is.
    func testASecondSaveDoesNotTakeOverAnEarlierUnsettledMove() throws {
        let first = try recordingWithAPhoto()
        try store.databaseWillMove(from: tmp, to: "Kitchen.db")
        try move(tmp, to: "Kitchen.db")
        let second = try recordingWithAPhoto()
        try store.databaseWillMove(from: tmp, to: "Hall.db")
        try move(tmp, to: "Hall.db")

        _ = try relaunch()
        XCTAssertEqual(try sessions(naming: "Kitchen.db").map(\.folder), [first])
        XCTAssertEqual(try sessions(naming: "Hall.db").map(\.folder), [second])
    }

    /// A session that cannot be written does not keep the others from being settled.
    func testASessionThatCannotBeWrittenDoesNotStopTheOthers() throws {
        let id = try recordingWithAPhoto()
        try store.databaseWillMove(from: tmp, to: "Kitchen.db")
        try move(tmp, to: "Kitchen.db")
        touch("A.db")
        let stuck = try makeSession(for: "A.db", photos: 1)
        try store.databaseWillMove(from: "A.db", to: "B.db")          // never made: its mark is only forgotten
        let stuckFolder = docs.appendingPathComponent("ManualPhotos").appendingPathComponent(stuck)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: stuckFolder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stuckFolder.path) }

        XCTAssertThrowsError(try ManualPhotoStore(documentsDirectory: docs).settleInterruptedMoves())
        XCTAssertEqual(try sessions(naming: "Kitchen.db").map(\.folder), [id])
    }

    /// A mark left by a save that was not a move goes when the scan is renamed: it cannot fire later.
    func testARenameForgetsAMarkLeftBehind() throws {
        touch("A.db")
        let id = try makeSession(for: "A.db", photos: 1)
        try store.databaseWillMove(from: "A.db", to: "B.db")
        try move("A.db", to: "C.db")
        try store.databaseMoved(from: "A.db", to: "C.db")
        XCTAssertEqual(try session(id).dbFilename, "C.db")
        XCTAssertNil(try session(id).movingTo)
        XCTAssertNil(try session(id).movingFileNumber)
    }

    // MARK: Completed

    func testASaveThatCompletesLeavesNoMark() throws {
        let id = try recordingWithAPhoto()
        try store.databaseWillMove(from: tmp, to: "Kitchen.db")
        try move(tmp, to: "Kitchen.db")
        try store.recordSavedDB(filename: "Kitchen.db")
        XCTAssertEqual(try session(id).dbFilename, "Kitchen.db")
        XCTAssertNil(try session(id).movingTo)
    }

    /// An opened scan is saved under a second name and stays (the database was in memory): the earlier file keeps
    /// its session, the second gets a copy, and neither notes a move.
    func testASaveAsASecondScanLeavesNoMarkOnEither() throws {
        touch("A.db")
        let original = try makeSession(for: "A.db", photos: 1)
        XCTAssertEqual(store.attachSession(for: "A.db"), original)
        try store.databaseWillMove(from: "A.db", to: "B.db")
        touch("B.db")
        try store.recordSavedDB(filename: "B.db", previous: "A.db")
        let copy = try XCTUnwrap(store.currentSessionId)
        XCTAssertNotEqual(copy, original)
        XCTAssertNil(try session(original).movingTo)
        XCTAssertNil(try session(copy).movingTo)
    }

    /// No session was current when the save was recorded (it could not be made when the scan began), so the save
    /// moved none: the mark stays, and the next launch moves the session the file left.
    func testASaveRecordedWithoutACurrentSessionLeavesTheMarkToTheNextLaunch() throws {
        touch(tmp)
        let id = try makeSession(for: tmp, photos: 1)
        try store.databaseWillMove(from: tmp, to: "Kitchen.db")
        try move(tmp, to: "Kitchen.db")
        try store.recordSavedDB(filename: "Kitchen.db")
        XCTAssertEqual(try session(id).movingTo, "Kitchen.db")

        _ = try relaunch()
        XCTAssertEqual(try sessions(naming: "Kitchen.db").map(\.folder), [id])
    }

    func testAMoveTheStoreIsToldOfLeavesNoMark() throws {
        let id = try recordingWithAPhoto()
        let recovering = ManualPhotoStore(documentsDirectory: docs)
        try recovering.databaseWillMove(from: tmp, to: "261214-201500.db")
        try move(tmp, to: "261214-201500.db")
        try recovering.databaseMoved(from: tmp, to: "261214-201500.db")
        XCTAssertEqual(try session(id).dbFilename, "261214-201500.db")
        XCTAssertNil(try session(id).movingTo)
    }

    // MARK: Marking

    func testAMoveOntoTheSameNameMarksNothing() throws {
        touch("Kitchen.db")
        let id = try makeSession(for: "Kitchen.db", photos: 1)
        try store.databaseWillMove(from: "Kitchen.db", to: "Kitchen.db")
        XCTAssertNil(try session(id).movingTo)
    }

    /// A session without a mark is written as before: readers that do not know the mark read the same file.
    func testASessionWithoutAMarkHasNoMarkInItsFile() throws {
        let id = try recordingWithAPhoto()
        let file = docs.appendingPathComponent("ManualPhotos").appendingPathComponent(id)
            .appendingPathComponent("session.json")
        let text = try String(contentsOf: file, encoding: .utf8)
        XCTAssertFalse(text.contains("movingTo"))
    }
}
