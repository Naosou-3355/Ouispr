// OuisprCore/Tests/OuisprCoreTests/HostReturnGuardTests.swift
// The limits that keep the return to the host app from looping (lot 1.9).
import XCTest
@testable import OuisprCore

final class HostReturnGuardTests: XCTestCase {

    // MARK: One trip per dictation

    func testBackgroundIsAReturn() {
        XCTAssertEqual(HostReturnGuard.afterStep(.background, leftActive: true, waits: 0, maxWaits: 3), .returned)
    }

    /// Alex's locked note: Ouispr left, the host bounced it straight back. Trying the next
    /// way is the loop, so the return stops on the gesture.
    func testLeavingAndComingBackStops() {
        XCTAssertEqual(HostReturnGuard.afterStep(.active, leftActive: true, waits: 0, maxWaits: 3), .stop)
    }

    /// A way that changed nothing (no link, a refused open) lets the next one run.
    func testAWayThatDidNothingTriesTheNext() {
        XCTAssertEqual(HostReturnGuard.afterStep(.active, leftActive: false, waits: 0, maxWaits: 3), .tryNext)
    }

    func testInactiveWaitsThenStopsRatherThanTryingAgain() {
        XCTAssertEqual(HostReturnGuard.afterStep(.inactive, leftActive: true, waits: 2, maxWaits: 3), .wait)
        XCTAssertEqual(HostReturnGuard.afterStep(.inactive, leftActive: true, waits: 3, maxWaits: 3), .stop)
    }

    // MARK: Breaker

    func testTwoTripsInTheWindowAreAllowed() {
        XCTAssertTrue(HostReturnGuard.allowsTrip(at: 100, after: []))
        XCTAssertTrue(HostReturnGuard.allowsTrip(at: 100, after: [95]))
    }

    func testAThirdTripInsideTenSecondsIsRefused() {
        XCTAssertFalse(HostReturnGuard.allowsTrip(at: 100, after: [92, 96]))
    }

    func testTripsOlderThanTheWindowDoNotCount() {
        XCTAssertTrue(HostReturnGuard.allowsTrip(at: 100, after: [85, 90, 96]))
        XCTAssertEqual(HostReturnGuard.recentStarts([85, 90, 96], at: 100), [96])
    }

    /// A clock set back must not leave starts "in the future" holding the breaker shut.
    func testStartsInTheFutureAreDropped() {
        XCTAssertTrue(HostReturnGuard.allowsTrip(at: 100, after: [150, 160]))
    }
}
