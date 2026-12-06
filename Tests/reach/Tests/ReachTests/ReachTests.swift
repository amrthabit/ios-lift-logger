import XCTest
@testable import Reach

final class ReachTests: XCTestCase {
    /// His hand checks, 2026-10-11: RDL at a max of 280, fresh and warm.
    func testHisRDLNumbers() {
        XCTAssertEqual(Reach.atLeast(weight: 205, max: 280, fatigue: 0), 10)
        XCTAssertEqual(Reach.atLeast(weight: 225, max: 280, fatigue: 0), 6)
    }

    /// The inverse really is the inverse of Fitbod's formula.
    func testRoundTrip() {
        for (w, e) in [(135.0, 200.0), (185, 280), (45, 70)] {
            let r = Reach.repsToFailure(weight: w, max: e)!
            let back = w * (1 + pow(r - 1, 0.85) / Reach.divisor(w))
            XCTAssertEqual(back, e, accuracy: 1e-6)
        }
    }

    /// At or past the max there is nothing honest to say.
    func testNothingPastTheMax() {
        XCTAssertNil(Reach.repsToFailure(weight: 280, max: 280))
        XCTAssertNil(Reach.atLeast(weight: 300, max: 280, fatigue: 0))
    }

    /// Fatigue and cold only ever take reps away, and never below one.
    func testFatigueAndCold() {
        let fresh = Reach.atLeast(weight: 185, max: 280, fatigue: 0)!
        XCTAssertLessThan(Reach.atLeast(weight: 185, max: 280, fatigue: 0.3)!, fresh)
        XCTAssertLessThan(Reach.atLeast(weight: 185, max: 280, fatigue: 0, warm: 0)!, fresh)
        XCTAssertEqual(Reach.atLeast(weight: 275, max: 280, fatigue: 0.6, warm: 0), 1)
    }

    /// The ramp: 95x10 then 135x8 before a 185 is well warmed; nothing is cold.
    func testWarmth() {
        XCTAssertEqual(Reach.warmth(rampLoad: 0), 0)
        let ramp = Reach.rampLoad([(95, 10), (135, 8)])
        XCTAssertEqual(ramp, 10 + 8, accuracy: 1e-9)   // each set at the heaviest so far
        XCTAssertGreaterThan(Reach.warmth(rampLoad: ramp), 0.8)
    }

    /// His numbers for the notch: about 1:55 after one hard set, 3:00 after two
    /// at a three minute rest, 3:21 after a third (slow tank left out, as he did).
    func testReadyTimes() {
        let one = Reach.secondsToReady(fast: 0.36, slow: 0)
        XCTAssertEqual(one, 115, accuracy: 1)
        let two = Reach.secondsToReady(fast: 0.36 + 0.36 * exp(-180 / 195.0), slow: 0)
        XCTAssertEqual(two, 180, accuracy: 1)
        let three = Reach.secondsToReady(fast: 0.2 + 0.36, slow: 0)
        XCTAssertEqual(three, 201, accuracy: 1)
    }

    /// The battery's top comes down with the slow tank, and the notch with it.
    func testBattery() {
        let b = Reach.battery(fast: 0.1, slow: 0.06)
        XCTAssertEqual(b.cap, 0.94, accuracy: 1e-9)
        XCTAssertEqual(b.level, 0.84, accuracy: 1e-9)
        XCTAssertEqual(b.notch, 0.8 * 0.94, accuracy: 1e-9)
        XCTAssertTrue(b.isReady)
        XCTAssertFalse(Reach.battery(fast: 0.36, slow: 0.03).isReady)
    }
}
