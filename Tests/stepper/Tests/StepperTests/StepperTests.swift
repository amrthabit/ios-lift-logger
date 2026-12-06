import XCTest
@testable import Stepper

/// Kilos as the screen shows them.
private func kg(_ lb: Double) -> Double { Stepper.kg(lb) }

final class StepperTests: XCTestCase {
    // HIS REPORT, 2026-10-08: 145lb, flip to kg, plus.
    func testAssistedBodyweightGoesBelowZeroMirrored() {
        // Floor 0 still stops at zero.
        XCTAssertEqual(Stepper.next(from: 0, ladder: .pounds, up: false), 0)
        // With a floor, minus from 0 walks the fine end first, as up does.
        XCTAssertEqual(Stepper.next(from: 0, ladder: .pounds, up: false, floor: -174), -2.5)
        XCTAssertEqual(Stepper.next(from: -20, ladder: .pounds, up: false, floor: -174), -25)
        XCTAssertEqual(Stepper.next(from: -25, ladder: .pounds, up: true, floor: -174), -20)
        XCTAssertEqual(Stepper.next(from: -20, ladder: .pounds, up: true, floor: -174), -17.5)
        // Never past the floor.
        XCTAssertEqual(Stepper.next(from: -170, ladder: .pounds, up: false, floor: -174), -174)
    }

    func testPlatesPerSide() {
        XCTAssertEqual(Stepper.plates(total: 135, kg: false)?.side, [45])
        XCTAssertEqual(Stepper.plates(total: 185, kg: false)?.side, [45, 25])
        XCTAssertEqual(Stepper.plates(total: 140, kg: false)?.side, [45, 2.5])
        XCTAssertEqual(Stepper.plates(total: 45, kg: false)?.side, [])
        XCTAssertNil(Stepper.plates(total: 30, kg: false))
        XCTAssertEqual(Stepper.plates(total: 100, kg: true)?.side, [25, 15])
        XCTAssertNil(Stepper.plates(total: 46, kg: false))
    }

    func testFlipThenPlusIsAFullKiloStep() {
        var s = Stepper()
        var w = 145.0
        // Minus then plus first, halving the step and landing back near 145.
        w = s.press(up: false, from: w, ladder: .pounds, key: "squat#0")   // 140
        w = s.press(up: true, from: w, ladder: .pounds, key: "squat#0")    // 142.5
        XCTAssertEqual(s.scale, 0.5)
        XCTAssertEqual(w, 142.5)
        w = s.flip(w, to: .kilos)
        XCTAssertEqual(kg(w), 65)
        w = s.press(up: true, from: w, ladder: .kilos, key: "squat#0")
        XCTAssertEqual(kg(w), 67.5)
    }

    func testPlusThenMinusHalvesInKilos() {
        var s = Stepper()
        var w = Stepper.lb(fromKg: 65)
        w = s.press(up: true, from: w, ladder: .kilos, key: "squat#0")
        XCTAssertEqual(kg(w), 67.5)
        w = s.press(up: false, from: w, ladder: .kilos, key: "squat#0")
        XCTAssertEqual(kg(w), 66.25)
        w = s.press(up: true, from: w, ladder: .kilos, key: "squat#0")
        XCTAssertEqual(kg(w), 66.85, accuracy: 0.05)   // a quarter step: 0.625
        w = s.press(up: true, from: w, ladder: .kilos, key: "squat#0")
        XCTAssertEqual(s.scale, 0.25)                  // never below a quarter
    }

    func testPlusThenMinusHalvesInPounds() {
        var s = Stepper()
        var w = 135.0
        w = s.press(up: true, from: w, ladder: .pounds, key: "bench#0")
        XCTAssertEqual(w, 140)
        w = s.press(up: false, from: w, ladder: .pounds, key: "bench#0")
        XCTAssertEqual(w, 137.5)
    }

    // HIS FUZZ TEST, 2026-10-08: a start of 135lb shown in kg is 61.25, and
    // plus went to 63.75. Off the grid, a press goes to the next grid point.
    func testOffGridKilosPlusLandsOnTheGrid() {
        var s = Stepper()
        let w = s.press(up: true, from: 135, ladder: .kilos, key: "squat#0")
        XCTAssertEqual(kg(w), 62.5)
    }

    func testOffGridKilosMinusLandsOnTheGrid() {
        var s = Stepper()
        let w = s.press(up: false, from: 135, ladder: .kilos, key: "squat#0")
        XCTAssertEqual(kg(w), 60)
    }

    func testOffGridPoundsLandsOnTheGrid() {
        var s = Stepper()
        XCTAssertEqual(s.press(up: true, from: Stepper.lb(fromKg: 60), ladder: .pounds, key: "x#0"), 135)
        var t = Stepper()
        XCTAssertEqual(t.press(up: false, from: Stepper.lb(fromKg: 60), ladder: .pounds, key: "x#0"), 130)
    }

    func testANewSetStartsAtTheFullStep() {
        var s = Stepper()
        var w = 135.0
        w = s.press(up: true, from: w, ladder: .pounds, key: "bench#0")
        w = s.press(up: false, from: w, ladder: .pounds, key: "bench#0")
        w = s.press(up: true, from: w, ladder: .pounds, key: "bench#1")
        XCTAssertEqual(w, 140)   // full 5lb grid again, from 137.5
    }

    func testSnapToKilos() {
        XCTAssertEqual(kg(Stepper.snapped(145, ladder: .kilos)), 65)
        XCTAssertEqual(kg(Stepper.snapped(135, ladder: .kilos)), 60)
        XCTAssertEqual(kg(Stepper.snapped(15, ladder: .kilos)), 6.25)   // 1.25 under 9kg
    }

    func testSnapBackToPounds() {
        XCTAssertEqual(Stepper.snapped(Stepper.lb(fromKg: 65), ladder: .pounds), 145)
        XCTAssertEqual(Stepper.snapped(Stepper.lb(fromKg: 67.5), ladder: .pounds), 150)
        XCTAssertEqual(Stepper.snapped(13, ladder: .pounds), 12.5)       // 2.5 under 20lb
    }

    func testFlipBackAndForthIsStable() {
        var s = Stepper()
        var w = 145.0
        for _ in 0..<5 {
            w = s.flip(w, to: .kilos)
            XCTAssertEqual(kg(w), 65)
            w = s.flip(w, to: .pounds)
            XCTAssertEqual(w, 145)
        }
    }

    func testEqualKilosStoreEqualPounds() {
        var s = Stepper()
        var a = Stepper.lb(fromKg: 60)
        for _ in 0..<4 { a = s.press(up: true, from: a, ladder: .kilos, key: "x#0") }
        XCTAssertEqual(a, Stepper.lb(fromKg: 70))
    }

    func testNeverBelowZero() {
        var s = Stepper()
        XCTAssertEqual(s.press(up: false, from: 0, ladder: .pounds, key: "x#0"), 0)
        XCTAssertEqual(s.press(up: false, from: 0, ladder: .kilos, key: "x#1"), 0)
    }
}
