// AssociationStatesTests.swift -- the clicks and open requests of Options > System
// (AssociationStates in FileTypes.swift). Nothing here reads or changes a real association.

import XCTest

final class AssociationStatesTests: XCTestCase {

    private let gzip = "org.gnu.gnu-zip-archive"
    private let zip = "public.zip-archive"

    private func loaded(gzip isOurs: Bool = false) -> AssociationStates {
        var states = AssociationStates()
        states.load([gzip: isOurs, zip: false])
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
        states.finishRequest(request, for: gzip, isOurs: true)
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
        states.finishRequest(request, for: gzip, isOurs: true)
        XCTAssertFalse(states.wantsOurs(gzip))
        XCTAssertEqual(states.typesToRequest, [gzip], "released again")
    }

    func testARefusedRequestShowsTheOldState() {
        var states = loaded()
        states.click(gzip, wantsOurs: true)
        let request = states.startRequest(gzip)
        states.finishRequest(request, for: gzip, isOurs: false)
        XCTAssertFalse(states.wantsOurs(gzip))
        XCTAssertEqual(states.typesToRequest, [])
    }

    func testAnotherReadingKeepsClicksAndOpenRequests() {
        var states = loaded()
        states.refresh(zip, isOurs: true)
        XCTAssertTrue(states.wantsOurs(zip), "a settled type follows the system")
        states.click(zip, wantsOurs: false)
        states.refresh(zip, isOurs: true)
        XCTAssertFalse(states.wantsOurs(zip))
        states.click(gzip, wantsOurs: true)
        _ = states.startRequest(gzip)
        states.refresh(gzip, isOurs: false)
        XCTAssertTrue(states.wantsOurs(gzip))
    }

    func testLoadingThePageUnlocksATypeThatWasNeverAnswered() {
        var states = loaded()
        states.click(gzip, wantsOurs: true)
        let lost = states.startRequest(gzip)
        states.load([gzip: false, zip: false])
        XCTAssertFalse(states.wantsOurs(gzip))
        states.click(gzip, wantsOurs: true)
        XCTAssertEqual(states.typesToRequest, [gzip])
        let request = states.startRequest(gzip)
        states.finishRequest(lost, for: gzip, isOurs: false)
        XCTAssertTrue(states.wantsOurs(gzip), "a late answer to the old request changes nothing")
        states.finishRequest(request, for: gzip, isOurs: true)
        XCTAssertTrue(states.isOurs(gzip))
    }
}
