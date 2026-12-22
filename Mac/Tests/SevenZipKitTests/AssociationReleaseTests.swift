// AssociationReleaseTests.swift -- who gets a file type that Options > System releases
// (AssociationRelease in FileTypes.swift). Nothing here reads or changes a real association.

import XCTest

final class AssociationReleaseTests: XCTestCase {

    private let ours = URL(fileURLWithPath: "/Apps/Zipwerk.app")
    private let archiver = URL(fileURLWithPath: "/Apps/Archiver.app")
    private let other = URL(fileURLWithPath: "/Apps/Other.app")

    private func owner(_ remembered: URL?, _ candidates: [URL]) -> URL? {
        AssociationRelease.newOwner(remembered: remembered, candidates: candidates) { $0 == ours }
    }

    func testTheOwnerBeforeUsComesFirst() {
        XCTAssertEqual(owner(other, [ours, archiver, other]), other)
    }

    func testWithoutOneTheNextApplicationThatOpensTheType() {
        XCTAssertEqual(owner(nil, [ours, archiver, other]), archiver)
        XCTAssertEqual(owner(ours, [ours, archiver]), archiver, "never ourselves")
    }

    func testNobodyElse() {
        XCTAssertNil(owner(nil, [ours]))
        XCTAssertNil(owner(ours, []))
    }

    func testTheOwnersAreStoredByExtension() {
        let before = Settings.previousTypeOwners
        defer { Settings.previousTypeOwners = before }
        Settings.previousTypeOwners = ["zip": "com.example.archiver"]
        XCTAssertEqual(Settings.previousTypeOwners, ["zip": "com.example.archiver"])
        Settings.previousTypeOwners = [:]
        XCTAssertEqual(Settings.previousTypeOwners, [:])
    }
}
