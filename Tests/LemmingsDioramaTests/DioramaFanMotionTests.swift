import LemmingsDiorama
import XCTest

final class DioramaFanMotionTests: XCTestCase {
    func testRotorUsesTheIntegratedPressureClockAndStopsForReduceMotion() {
        let stop = DioramaFanMotion.rotor(poweredTicks: 15, pressure: 1, held: false, fraction: 0.6, reducedMotion: false)
        XCTAssertEqual(stop.angle, 0)
        XCTAssertEqual(stop.compression, 0)
        let ready = DioramaFanMotion.rotor(poweredTicks: 15, pressure: 0, held: true, fraction: 0, reducedMotion: false)
        let waiting = DioramaFanMotion.rotor(poweredTicks: 15, pressure: 0, held: true, fraction: 1, reducedMotion: false)
        XCTAssertEqual(ready, waiting)
        XCTAssertGreaterThan(ready.compression, stop.compression)
        let before = DioramaFanMotion.rotor(poweredTicks: 15, pressure: 0.5, held: true, fraction: 1, reducedMotion: false)
        let after = DioramaFanMotion.rotor(poweredTicks: 15.5, pressure: 0.8, held: true, fraction: 0, reducedMotion: false)
        XCTAssertEqual(before.angle, after.angle)
        let quiet = DioramaFanMotion.rotor(poweredTicks: 15.5, pressure: 0.8, held: true, fraction: 0.5, reducedMotion: true)
        XCTAssertEqual(quiet.angle, 0)
        XCTAssertEqual(quiet.compression, after.compression)
    }

    func testWindKeepsItsPhaseAndNativeReceiverAcrossSections() throws {
        let left = draft(from: [11, -34], to: [87, -34], width: 70, reducedMotion: false, clock: 4.9)
        let right = draft(from: [-49, -34], to: [27, -34], width: 70, reducedMotion: false, clock: 4.9)
        let shared = try XCTUnwrap(left.first { !$0.contact && $0.tail.x > 60 && $0.tip.x < 70 })
        XCTAssertTrue(right.contains { abs($0.tail.x - (shared.tail.x - 60)) < 0.0001
                && abs($0.tip.z - shared.tip.z) < 0.0001 })
        XCTAssertTrue(left.contains { !$0.contact })
        let contact = right.filter(\.contact)
        XCTAssertEqual(contact.count, 1)
        XCTAssertEqual(contact.first?.tip.x, 27)
        XCTAssertEqual(contact.first?.tip.y, -34)
        XCTAssertTrue(left.allSatisfy { (0...70).contains($0.tail.x) && (0...70).contains($0.tip.x) })
        XCTAssertTrue(right.allSatisfy { (0...70).contains($0.tail.x) && (0...70).contains($0.tip.x) })
        XCTAssertFalse(left.contains(where: \.contact))
    }

    func testReducedMotionKeepsTheRecordedForceDirectionAtTheReceiver() throws {
        let still = draft(from: [12, -15], to: [46, -29], width: 80, reducedMotion: true)
        let later = draft(from: [12, -15], to: [46, -29], width: 80, reducedMotion: true, clock: 30)
        XCTAssertEqual(still, later)
        let mark = try XCTUnwrap(still.first)
        XCTAssertEqual(still.count, 1)
        XCTAssertTrue(mark.contact)
        XCTAssertEqual(mark.tail.y, mark.tip.y)
        XCTAssertLessThan(mark.tail.x, mark.tip.x)

        let calm = draft(from: [12, -15], to: [46, -29], width: 80, reducedMotion: false, pressure: 0)
        XCTAssertTrue(calm.isEmpty)
    }

    private func draft(from source: SIMD2<Float>, to target: SIMD2<Float>, width: Float, reducedMotion: Bool,
                       clock: Double = 7, pressure: Double = 0.75) -> [DioramaFanMotion.Streak] {
        DioramaFanMotion.draft(from: source, to: target, force: [0.54, 0], poweredTicks: clock,
                               pressure: pressure, fraction: 0, width: width, height: 60, depth: 5.2,
                               reducedMotion: reducedMotion)
    }
}
