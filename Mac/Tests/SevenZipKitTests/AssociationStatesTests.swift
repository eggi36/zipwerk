// AssociationStatesTests.swift -- the clicks and open requests of Options > System
// (AssociationStates in FileTypes.swift). Nothing here reads or changes a real association.

import XCTest

final class AssociationStatesTests: XCTestCase {

    private let gzip = "org.gnu.gnu-zip-archive"
    private let zip = "public.zip-archive"

    private let ours = AssociationStates.Reading(owner: URL(fileURLWithPath: "/Apps/Zipwerk.app"), isOurs: true)
    private let theirs = AssociationStates.Reading(owner: URL(fileURLWithPath: "/Apps/Other.app"), isOurs: false)

    private func loaded() -> AssociationStates {
        var states = AssociationStates()
        states.load([gzip: theirs, zip: theirs])
        return states
    }

    func testATypeWithAnOpenRequestIsNotAskedForAgain() {
        var states = loaded()
        states.click(gzip, wantsOurs: true)
        XCTAssertEqual(states.typesToRequest, [gzip])
        let request = states.startRequest(gzip)
        states.click(gzip, wantsOurs: true)              // the gzip row, after the gz row
        states.click(zip, wantsOurs: true)
        XCTAssertEqual(states.typesToRequest, [zip])
        states.finishRequest(request, for: gzip, reading: ours)
        XCTAssertTrue(states.isOurs(gzip))
        XCTAssertEqual(states.typesToRequest, [zip])
    }

    func testTheLastClickCounts() {
        var states = loaded()
        states.click(gzip, wantsOurs: true)
        states.click(gzip, wantsOurs: false)
        XCTAssertEqual(states.typesToRequest, [])

        states.click(gzip, wantsOurs: true)
        let request = states.startRequest(gzip)
        states.click(gzip, wantsOurs: false)
        states.finishRequest(request, for: gzip, reading: ours)
        XCTAssertFalse(states.wantsOurs(gzip))
        XCTAssertEqual(states.typesToRequest, [gzip], "released again")
    }

    func testARefusedRequestShowsTheOldState() {
        var states = loaded()
        states.click(gzip, wantsOurs: true)
        let request = states.startRequest(gzip)
        states.finishRequest(request, for: gzip, reading: theirs)
        XCTAssertFalse(states.wantsOurs(gzip))
        XCTAssertEqual(states.typesToRequest, [])
    }

    func testAnotherReadingKeepsClicksAndOpenRequests() {
        var states = loaded()
        states.refresh(zip, reading: ours)
        XCTAssertTrue(states.wantsOurs(zip), "a settled type follows the system")
        states.click(zip, wantsOurs: false)
        states.refresh(zip, reading: ours)
        XCTAssertFalse(states.wantsOurs(zip))
        states.click(gzip, wantsOurs: true)
        _ = states.startRequest(gzip)
        states.refresh(gzip, reading: theirs)
        XCTAssertTrue(states.wantsOurs(gzip))
    }

    /// Clicked off again before the answer: the type looks settled, but its request is still open.
    /// Another reading must not touch it, or the answer would win over the last click.
    func testAnotherReadingLeavesATypeClickedBackWhileItsRequestIsOpen() {
        var states = loaded()
        states.click(gzip, wantsOurs: true)
        let request = states.startRequest(gzip)
        states.click(gzip, wantsOurs: false)
        states.refresh(gzip, reading: theirs)
        states.finishRequest(request, for: gzip, reading: ours)
        XCTAssertEqual(states.typesToRequest, [gzip])
    }

    /// The owner stays with the state it was read with: the row never shows us as the owner of a
    /// type it also calls not ours.
    func testTheOwnerChangesOnlyWithTheState() {
        var states = loaded()
        states.click(gzip, wantsOurs: true)
        let request = states.startRequest(gzip)
        states.refresh(gzip, reading: ours)              // another type's answer came first
        XCTAssertFalse(states.isOurs(gzip))
        XCTAssertEqual(states.owner(gzip), theirs.owner)
        states.finishRequest(request, for: gzip, reading: ours)
        XCTAssertTrue(states.isOurs(gzip))
        XCTAssertEqual(states.owner(gzip), ours.owner)
    }

    func testLoadingThePageUnlocksATypeThatWasNeverAnswered() {
        var states = loaded()
        states.click(gzip, wantsOurs: true)
        let lost = states.startRequest(gzip)
        states.load([gzip: theirs, zip: theirs])
        XCTAssertFalse(states.wantsOurs(gzip))
        states.click(gzip, wantsOurs: true)
        XCTAssertEqual(states.typesToRequest, [gzip])
        let request = states.startRequest(gzip)
        states.finishRequest(lost, for: gzip, reading: theirs)
        XCTAssertTrue(states.wantsOurs(gzip), "a late answer to the old request changes nothing")
        states.finishRequest(request, for: gzip, reading: ours)
        XCTAssertTrue(states.isOurs(gzip))
    }
}
