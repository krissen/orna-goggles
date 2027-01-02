import XCTest
@testable import GogglesCore

final class NamesHintTests: XCTestCase {
    /// A war with one pair read. The names are invented.
    private let read: War = {
        var log = WarLog()
        log.read([(0.24, 0.128, 0.95, "KINGDOM WAR"), (0.52, 0.222, 1, "VS"), (0.27, 0.245, 1, "NORTHREACH"), (0.75, 0.246, 1, "SOUTHMARCH"),
                  (0.28, 0.584, 1, "Attack"), (0.72, 0.584, 1, "Defense"), (0.22, 0.641, 0.95, "NORTHREACH"),
                  (0.53, 0.81, 0.67, "VS"), (0.4, 0.672, 0.99, "QUEEN"), (0.4, 0.69, 0.68, "VS"), (0.4, 0.709, 1, "KING"), (0.4, 0.737, 0.84, "REPLAY"),
                  (0.2, 0.714, 0.9, "Alder"), (0.2, 0.731, 0.9, "Level 250 Deity"), (0.7, 0.714, 0.2, "Birch the Tall"),
                  (0.53, 0.81, 0.67, "VS"), (0.28, 0.823, 0.9, "Cedar"), (0.76, 0.817, 0.9, "Dogwood")],
                 at: Date(timeIntervalSince1970: 0), day: "2026-01-01")
        return log.wars[0].war
    }()

    func testTheHintIsShownOverAReadWarUntilDismissed() {
        XCTAssertTrue(WarLog().hintsAtNames(over: read, dismissed: false))
        XCTAssertFalse(WarLog().hintsAtNames(over: read, dismissed: true))
        XCTAssertFalse(WarLog().hintsAtNames(over: War(), dismissed: false), "no pair read")
    }

    func testTheHintIsGoneOnceAnyNamesAreKnown() {
        var log = WarLog()
        log.learn(["Northreach": []])
        XCTAssertTrue(log.hintsAtNames(over: read, dismissed: false), "a page that named nobody")
        log.learn(["Southmarch": ["Gorse"]])
        XCTAssertFalse(log.hintsAtNames(over: read, dismissed: false))
    }

    func testNamesBroughtByAnImportCount() {
        var other = WarLog()
        other.learn(["Southmarch": ["Gorse"]])
        var log = WarLog()
        log.merge(other)
        XCTAssertFalse(log.hintsAtNames(over: read, dismissed: false))
    }
}
