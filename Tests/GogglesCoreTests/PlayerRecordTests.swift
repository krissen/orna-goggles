import Vision
import XCTest
@testable import GogglesCore

final class PlayerRecordTests: XCTestCase {
    private typealias Row = (left: Double, right: Double, y: Double, text: String)
    /// The screen as the text reader gives it: tabs, labels and values, each with its place.
    private let screen: [Row] = [
        (0.04, 0.32, 0.05, "Achievements"), (0.30, 0.70, 0.05, "Player Record"), (0.68, 0.96, 0.05, "Leaderboards"),
        (0.30, 0.70, 0.113, "PLAYER"), (0.04, 0.10, 0.169, "Level"), (0.04, 0.20, 0.203, "Ascension Level"), (0.04, 0.14, 0.238, "Kingdom"),
        (0.04, 0.12, 0.305, "Class"), (0.04, 0.14, 0.374, "Playtime"), (0.30, 0.70, 0.428, "RANKINGS"),
        (0.04, 0.16, 0.483, "Global Rank"), (0.04, 0.18, 0.520, "Regional rank"), (0.04, 0.22, 0.556, "Competitive rank"), (0.30, 0.70, 0.600, "EQUIPMENT"),
        (0.04, 0.16, 0.650, "Wooden Staff"),
        (0.94, 0.96, 0.171, "120"), (0.96, 0.96, 0.205, "7"), (0.84, 0.96, 0.240, "Testhold"), (0.80, 0.96, 0.307, "Mage • Seer"),
        (0.88, 0.96, 0.376, "12d, 3h"), (0.84, 0.96, 0.486, "#4 321"), (0.90, 0.96, 0.521, "#87"), (0.84, 0.96, 0.559, "#1 005"),
    ]
    /// The end of the statistics list: no heading in view.
    private let tail: [Row] = [
        (0.04, 0.16, 0.10, "Monsters slain"), (0.88, 0.96, 0.10, "9 876"), (0.04, 0.16, 0.15, "Bosses slain"), (0.90, 0.96, 0.15, "432"),
        (0.04, 0.16, 0.20, "Endless record"), (0.88, 0.96, 0.20, "Floor 31"),
    ]

    func testLabelsAndValuesArePairedByHeight() {
        let read = PlayerScreen(rows: screen)
        XCTAssertTrue(read.headed)
        XCTAssertEqual(read.stats["Global Rank"], "#4 321")
        XCTAssertEqual(read.stats["Class"], "Mage • Seer")
        XCTAssertEqual(read.stats["Playtime"], "12d, 3h")
        // The tabs stand side by side too, and a line of equipment has no value.
        XCTAssertNil(read.stats["Achievements"])
        XCTAssertNil(read.stats["Wooden Staff"])
        // The question mark after a value, read as a character, and a label of the screen behind.
        let odd = PlayerScreen(rows: screen + [(0.04, 0.3, 0.7, "Towers cleared"), (0.8, 0.96, 0.7, "96 ?"), (0.04, 0.2, 0.8, "ATTACK"), (0.7, 0.96, 0.8, "(+882) 2088")])
        XCTAssertEqual(odd.stats["Towers cleared"], "96")
        XCTAssertNil(odd.stats["ATTACK"])
        XCTAssertEqual(odd.under["Towers cleared"], "EQUIPMENT")
        XCTAssertEqual(odd.under["Kingdom"], "PLAYER")
        // A row half hidden at the top of the list, as the phone read it, and the app's own page with its "Rankings".
        let cut = PlayerScreen(rows: [(0.4, 0.6, 0.02, "EVENTS"), (0.04, 0.3, 0.05, "ste Froctfallen"), (0.8, 0.96, 0.05, "Rank 1.I.")])
        XCTAssertEqual(cut.stats, [:])
        XCTAssertFalse(PlayerScreen(rows: [(0.04, 0.2, 0.1, "Rankings"), (0.04, 0.2, 0.2, "Global Rank"), (0.8, 0.96, 0.2, "#5")]).headed)
        XCTAssertEqual(read.stats.count, 8)
    }

    func testTheListEndsWhereNothingFollowsItsLastLine() {
        XCTAssertTrue(PlayerScreen(rows: tail + [(0.04, 0.3, 0.835, "Entries completed")]).reachesEnd)
        XCTAssertFalse(PlayerScreen(rows: tail + [(0.04, 0.3, 0.88, "Fish caught")]).reachesEnd)
        // The last line at the foot of the screen, as it can come to rest, and without its value.
        XCTAssertTrue(PlayerScreen(rows: tail + [(0.04, 0.3, 0.935, "Entries completed"), (0.9, 0.96, 0.935, "125")]).reachesEnd)
        XCTAssertFalse(PlayerScreen(rows: tail + [(0.04, 0.3, 0.935, "Entries completed")]).reachesEnd)
        // A value and a heading low on the screen are no labels, and an empty screen has no end.
        XCTAssertTrue(PlayerScreen(rows: tail + [(0.8, 0.96, 0.95, "12")]).reachesEnd)
        XCTAssertFalse(PlayerScreen(rows: []).reachesEnd)
    }

    func testARowAtTheEdgeAddsNoLineButRenewsOne() {
        var log = RankLog()
        log.take(PlayerScreen(rows: screen + [(0.04, 0.3, 0.958, "Itame linoradad"), (0.9, 0.96, 0.958, "/ 102")]), day: "2026-01-02")
        XCTAssertNil(log.measurements[0].stats["Itame linoradad"])
        XCTAssertEqual(log.measurements[0].stats.count, 8)
        log.take(PlayerScreen(rows: screen.filter { $0.y != 0.171 && $0.text != "Level" } + [(0.04, 0.1, 0.96, "Level"), (0.9, 0.96, 0.96, "121")]), day: "2026-01-02")
        XCTAssertEqual(log.measurements[0].stats["Level"], "121")
        XCTAssertEqual(log.measurements[0].stats.count, 8)
    }

    func testValuesAsNumbers() {
        var log = RankLog()
        log.take(PlayerScreen(rows: screen + [(0.04, 0.16, 0.9, "Riftfall"), (0.84, 0.96, 0.9, "Rank 65")]), day: "2026-01-02")
        let day = log.measurements[0]
        XCTAssertEqual(day.number(RankLog.global), 4321)
        XCTAssertEqual(day.number(RankLog.regional), 87)
        XCTAssertEqual(day.number("Riftfall"), 65)
        XCTAssertNil(day.number("Playtime"))
        XCTAssertNil(day.number("Kingdom"))
        let odd = RankLog.Measurement(day: "", stats: ["a": "84 3", "b": "2 464 687m", "c": "2464 687m", "d": "2023-05-07", "e": "Floor 470"])
        XCTAssertEqual(["a", "b", "c", "d", "e"].map(odd.number), [84, 2464687, 2464687, nil, 470])
    }

    func testDaysWithoutAPlaceTakeTheLatestSquare() {
        var log = RankLog()
        XCTAssertEqual(log.placeUnplaced(), 0)
        _ = log.importCSV("2025-01-01;9;30;120\n2025-01-02;9;29;120")
        XCTAssertEqual(log.placeUnplaced(), 0)
        log.take(PlayerScreen(rows: screen), day: "2026-01-02", latitude: 59.4, longitude: 13.5)
        XCTAssertEqual(log.placeUnplaced(), 2)
        XCTAssertEqual(Set(log.measurements.map(\.region)), ["50–60°N 10–20°E"])
        // The middle of the square, not the place of another day.
        XCTAssertEqual(log.measurements[0].latitude, 55)
        XCTAssertEqual(log.placeUnplaced(), 0)
    }

    func testTheDayGrowsAsThePlayerScrolls() {
        var log = RankLog()
        // Some other screen, before anything is known: nothing is taken.
        XCTAssertFalse(log.take(PlayerScreen(rows: tail), day: "2026-01-02"))
        XCTAssertTrue(log.take(PlayerScreen(rows: screen), day: "2026-01-02", latitude: 59.4, longitude: 13.5))
        XCTAssertFalse(log.take(PlayerScreen(rows: screen), day: "2026-01-02"))
        // The statistics heading with the first two lines, then the rest of the list without a heading.
        XCTAssertTrue(log.take(PlayerScreen(rows: [(0.30, 0.70, 0.05, "STATISTICS")] + Array(tail.prefix(4))), day: "2026-01-02"))
        XCTAssertTrue(log.take(PlayerScreen(rows: tail), day: "2026-01-02"))
        XCTAssertEqual(log.measurements.count, 1)
        XCTAssertEqual(log.measurements[0].number("Endless record"), 31)
        XCTAssertEqual(log.measurements[0].number(RankLog.competitive), 1005)
        XCTAssertEqual(log.measurements[0].latitude, 59.4)
        XCTAssertEqual(log.sections?["Bosses slain"], "STATISTICS")
        XCTAssertEqual(log.sections?[RankLog.regional], "RANKINGS")
        log.remove("Bosses slain", day: "2026-01-02")
        XCTAssertNil(log.measurements[0].stats["Bosses slain"])
        XCTAssertNil(log.sections?["Bosses slain"])
    }

    func testTheRegionIsASquareOfTenDegrees() {
        func region(_ latitude: Double, _ longitude: Double) -> String? {
            RankLog.Measurement(day: "", stats: [:], latitude: latitude, longitude: longitude).region
        }
        XCTAssertEqual(region(59.4, 13.5), "50–60°N 10–20°E")
        XCTAssertEqual(region(-5.2, -73.9), "0–10°S 70–80°W")
        XCTAssertEqual(region(60, 0), "60–70°N 0–10°E")
        XCTAssertNil(RankLog.Measurement(day: "", stats: [:]).region)
    }

    func testImportOfTheOldFile() {
        var log = RankLog()
        log.take(PlayerScreen(rows: screen), day: "2025-03-02")
        let unread = log.importCSV("Date;Global;Regional;Competitive;\n2025-03-01;700;30;120;\n2025-03-02;699;30;121;\n2025-03-03;No match;No match;No match;\n\n")
        XCTAssertEqual(unread, ["2025-03-03;No match;No match;No match;"])
        XCTAssertEqual(log.measurements.map(\.day), ["2025-03-01", "2025-03-02"])
        XCTAssertEqual(log.measurements[0].number(RankLog.regional), 30)
        // The day the app had read itself is kept.
        XCTAssertEqual(log.measurements[1].number(RankLog.global), 4321)
    }

    func testTheLogSurvivesBeingSavedAndMerged() throws {
        var log = RankLog()
        log.take(PlayerScreen(rows: screen), day: "2026-01-02", latitude: 59.4, longitude: 13.5)
        let saved = try JSONDecoder().decode(RankLog.self, from: JSONEncoder().encode(log))
        XCTAssertEqual(saved, log)
        var other = RankLog()
        _ = other.importCSV("2026-01-01;5;5;5;\n2026-01-02;5;5;5;")
        other.merge(saved)
        XCTAssertEqual(other.measurements.map { $0.number(RankLog.global) }, [5, 4321])
        log.merge(other)
        XCTAssertEqual(log.measurements.map { $0.number(RankLog.global) }, [5, 4321])
    }

    /// The player's own file, when it is on this machine.
    func testThePlayersOwnFileIsReadWhole() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("local/rank/orna_rank.csv")
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { throw XCTSkip("no local rank file") }
        var log = RankLog()
        XCTAssertEqual(log.importCSV(text), [])
        XCTAssertEqual(log.measurements.count, 80)
        XCTAssertEqual(log.measurements.first?.day, "2024-08-14")
    }

    /// Recordings of the player scrolling through the whole record, as frames, when they are on this machine:
    /// a calm one, and one that visits other screens and scrolls fast before a calm pass at the end.
    /// Read at two frames a second and at the app's pace of one every two seconds.
    func testRecordedScrollsAreReadWhole() throws {
        let local = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("local/rank")
        var read = 0
        for name in ["frames-clean", "frames-noisy"] {
            let frames = ((try? FileManager.default.contentsOfDirectory(at: local.appendingPathComponent(name), includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.pathExtension == "png" }.sorted { $0.path < $1.path }
            guard !frames.isEmpty else { continue }
            read += 1
            let screens = try frames.map { frame in
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                try VNImageRequestHandler(url: frame).perform([request])
                return PlayerScreen(rows: (request.results ?? []).compactMap { result in
                    result.topCandidates(1).first.map { (left: result.boundingBox.minX, right: result.boundingBox.maxX, y: 1 - result.boundingBox.midY, text: $0.string) }
                })
            }
            for pace in [1, 4] {
                var log = RankLog()
                for (at, screen) in screens.enumerated() where at % pace == 0 { log.take(screen, day: "2026-12-27") }
                let day = try XCTUnwrap(log.measurements.first, name)
                print("READ", name, pace, day.stats.count, day.stats.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " | "))
                XCTAssertEqual(day.number(RankLog.global), 2516, name)
                XCTAssertEqual(day.number(RankLog.regional), 122, name)
                XCTAssertEqual(day.number(RankLog.competitive), 1196, name)
                // At the slow pace a fast scroll passes whole sections by; the app reads this screen at the fast one.
                guard pace == 1 else { continue }
                XCTAssertFalse((day.stats["Kingdom"] ?? "").isEmpty, name)
                XCTAssertEqual(day.stats["Kingsfall"], "Rank 11", name)
                XCTAssertEqual(day.stats["Coliseum wins"], "2", name)
                XCTAssertEqual(day.number("Monsters slain"), 230288, name)
                XCTAssertEqual(day.number("Entries completed"), 525, name)
                XCTAssertEqual(day.number("Riftfall"), 65, name)
                XCTAssertEqual(day.number("Monuments cleared"), 84, name)
                // Nothing of the menu behind, of the headings the close button cuts in two, or of icons read as letters.
                XCTAssertEqual(day.stats.count, 54, name)
            }
        }
        if read == 0 { throw XCTSkip("no local frames") }
    }

    func testASpellingTheLogHasIsKept() {
        func events(_ label: String, _ value: String) -> PlayerScreen {
            PlayerScreen(rows: [(0.4, 0.6, 0.1, "EVENTS"), (0.1, 0.3, 0.2, label), (0.8, 0.96, 0.2, value)])
        }
        var log = RankLog()
        // The misspelling is read first, and the right spelling twice: the one read most often is kept.
        log.take(events("Frosttallen", "Rank 44"), day: "2026-01-01")
        log.take(events("Frostfallen", "Rank 44"), day: "2026-01-01")
        XCTAssertEqual(log.measurements[0].stats.keys.sorted(), ["Frosttallen"])
        log.take(events("* Frostfallen", "Rank 44"), day: "2026-01-01")
        XCTAssertEqual(log.measurements[0].stats.keys.sorted(), ["Frostfallen"])
        // The next day keeps the spelling of the day before.
        log.take(events("Frosttallen", "Rank 43"), day: "2026-01-02")
        XCTAssertEqual(log.measurements.map { $0.number("Frostfallen") }, [44, 43])
        // As the phone read it: the wrong spelling more often than the right one, which another label bears out.
        var phone = RankLog()
        for _ in 0..<3 { phone.take(events("Frosttallen", "Rank 44"), day: "2026-01-01") }
        for _ in 0..<2 { phone.take(events("Frostfallen: Chapter 4", "Rank 1"), day: "2026-01-01") }
        phone.take(events("Frostfallen", "Rank 44"), day: "2026-01-01")
        XCTAssertEqual(phone.measurements[0].stats.keys.sorted(), ["Frostfallen", "Frostfallen: Chapter 4"])
        XCTAssertFalse(RankLog.near("Path of Agony", "Path of Anguish", sameValue: true))
        XCTAssertTrue(RankLog.near("Caliseurn wins", "Coliseum wins", sameValue: true))
    }

    private let listed = ["Beastfelled", "Kingsfall", "Ornaversary!", "Ragnarok", "Riftfall", "Terra's Day", "Terra's Legacy", "The Plight of Apollyon", "Wyrmhunt"]

    /// The left ones are all the misread events in the phone's saved readings and the recordings of the record.
    func testAMisreadEventGetsItsListedName() {
        let misread = ["Beasttelled": "Beastfelled", "Reactfelled": "Beastfelled", "Rittfall": "Riftfall", "Kingstall": "Kingsfall", "a Wyrmhunt": "Wyrmhunt",
                       "Ornaversary:": "Ornaversary!", "The Plight of Apollyor": "The Plight of Apollyon"]
        for (read, event) in misread { XCTAssertEqual(PlayerScreen.listed(read, in: listed), event, read) }
        for event in listed { XCTAssertEqual(PlayerScreen.listed(event, in: listed), event) }
        // Not on the list, another name that is alike, and an event that follows a listed one.
        for other in ["Frostfallen", "Frosttallen", "ste Froctfallen", "King's Guard", "Riftfall II", "Riftfall 2", "Rittfall 2", "Ragnarok: Chapter 2", "Level"] {
            XCTAssertNil(PlayerScreen.listed(other, in: listed), other)
        }
        XCTAssertNil(PlayerScreen.listed("Riftfald", in: ["Riftfall", "Riftfalx"]), "two as near")
        XCTAssertNil(PlayerScreen.listed("Rittfall", in: []))
    }

    /// From the recordings and the phone's saved readings, as above.
    func testAMisreadLineOfTheGameGetsItsName() {
        let misread = ["Bosses slair": "Bosses slain", "bosses slam": "Bosses slain", "Bossi, slain": "Bosses slain", "Monaters slaim": "Monsters slain",
                       "Plavers defeated": "Players defeated", "Quests conaleted": "Quests completed", "Fish Crught": "Fish caught",
                       "Path of lorment": "Path of Torment", "Path of Melancholy.": "Path of Melancholy", "Titantelled Guild": "Titanfelled Guild"]
        let all = PlayerScreen.names(under: nil, events: listed)
        for (read, name) in misread { XCTAssertEqual(PlayerScreen.listed(read, in: all), name, read) }
        for name in all { XCTAssertEqual(PlayerScreen.listed(name, in: all), name) }
        // Read from a row half hidden, other rows of the record, and lines the game may get.
        for other in ["Bosses sram", "Busses oran", "Monster", "Level 10", "Level", "Class", "Kingdom", "Global Rank", "Regional rank", "Bosses slain twice",
                      "Areas lost", "Path of Sorrow", "Hunter's Guild"] {
            XCTAssertNil(PlayerScreen.listed(other, in: all), other)
        }
        // No two names are near enough to be taken for each other.
        for (at, a) in all.enumerated() { for b in all[(at + 1)...] { XCTAssertGreaterThanOrEqual(RaidReader.distance(War.letters(a), War.letters(b)), 4, a + ", " + b) } }
    }

    /// A screenshot without a date and without a heading counts only when it continues a day the log has.
    func testAMisreadLineStillContinuesASavedDay() throws {
        let file = #"{"measurements": [{"day": "2026-01-01", "stats": {"Players defeated": "1 234", "Bosses slain": "98 363"}}]}"#
        let log = try JSONDecoder().decode(RankLog.self, from: Data(file.utf8))
        func row(_ y: Double, _ label: String, _ value: String) -> [Row] { [(0.04, 0.3, y, label), (0.8, 0.96, y, value)] }
        let screen = PlayerScreen(rows: row(0.2, "Plavers defeated", "1 234") + row(0.3, "Bosses slair", "98 363"))
        XCTAssertFalse(screen.headed)
        XCTAssertTrue(log.holds(screen, events: listed))
        // A line whose value could not be read is reported under its listed name.
        var half = PlayerScreen(rows: row(0.2, "Plavers defeated", "l.I.") + row(0.3, "Bosses slain", "98 363"))
        half.correct(events: listed)
        XCTAssertEqual(log.unread(half), ["Players defeated"])
    }

    func testALineIsComparedWithThoseUnderItsHeading() {
        func row(_ y: Double, _ label: String, _ value: String) -> [Row] { [(0.04, 0.3, y, label), (0.8, 0.96, y, value)] }
        var page = PlayerScreen(rows: [(0.4, 0.6, 0.15, "EVENTS")] + row(0.2, "Kingstall", "Rank 11") + row(0.3, "Beasttelled", "Rank 26")
            + row(0.35, "Beastfelled", "Rank 27") + [(0.4, 0.6, 0.4, "GUILDS")] + row(0.5, "Wyrmhumt", "Level 3") + row(0.55, "Titantelled Guild", "Level 54"))
        XCTAssertEqual(page.correct(events: listed).map { $0.read + " " + $0.name }, ["Kingstall Kingsfall", "Titantelled Guild Titanfelled Guild"])
        // Two rows are two, and a guild is not compared with events.
        XCTAssertEqual(page.stats, ["Kingsfall": "Rank 11", "Beasttelled": "Rank 26", "Beastfelled": "Rank 27", "Wyrmhumt": "Level 3", "Titanfelled Guild": "Level 54"])
        XCTAssertEqual(page.under["Kingsfall"], "EVENTS")
        XCTAssertNil(page.under["Kingstall"])
        // Scrolled past the heading, and at the lower edge.
        var rest = PlayerScreen(rows: row(0.2, "Rittfall", "Rank 65") + row(0.96, "a Wyrmhunt", "Rank 46"))
        rest.correct(events: listed)
        XCTAssertEqual(rest.stats, ["Riftfall": "Rank 65", "Wyrmhunt": "Rank 46"])
        XCTAssertEqual(rest.atEdge, ["Wyrmhunt"])
    }

    func testSavedMisreadEventsAreMergedAndNoValueIsLost() throws {
        let file = """
        {"measurements": [
          {"day": "2026-01-01", "stats": {"Kingstall": "Rank 12"}, "seen": {"Kingstall": 3}},
          {"day": "2026-01-02", "stats": {"Kingstall": "Rank 11", "Kingsfall": "Rank 11", "Bosses sram": "70 303", "Bosses slain": "98 363"}, "seen": {"Kingstall": 2, "Kingsfall": 9}}],
         "sections": {"Kingstall": "EVENTS", "Kingsfall": "EVENTS", "Bosses sram": "STATISTICS", "Bosses slain": "STATISTICS"}}
        """
        var log = try JSONDecoder().decode(RankLog.self, from: Data(file.utf8))
        let done = log.correct(events: listed)
        XCTAssertEqual(done.map { [$0.read, $0.name, "\($0.days)", "\($0.kept)"] }, [["Kingstall", "Kingsfall", "2", "0"]])
        XCTAssertEqual(log.measurements.map { $0.number("Kingsfall") }, [12, 11])
        XCTAssertEqual(log.measurements.map { $0.stats["Kingstall"] }, [nil, nil])
        XCTAssertEqual(log.measurements[1].seen, ["Kingsfall": 11])
        XCTAssertNil(log.sections?["Kingstall"])
        XCTAssertEqual(log.measurements[1].stats["Bosses sram"], "70 303")
        XCTAssertTrue(log.correct(events: listed).isEmpty)
        // Two values the same day: both lines stand, on that day only.
        var two = try JSONDecoder().decode(RankLog.self, from: Data(file.replacingOccurrences(of: "\"Kingstall\": \"Rank 11\"", with: "\"Kingstall\": \"Rank 1\"").utf8))
        XCTAssertEqual(two.correct(events: listed).map { [$0.days, $0.kept] }, [[1, 1]])
        XCTAssertEqual(two.measurements.map { $0.number("Kingstall") }, [nil, 1])
        XCTAssertEqual(two.measurements.map { $0.number("Kingsfall") }, [12, 11])
        XCTAssertEqual(two.sections?["Kingstall"], "EVENTS")
    }

    func testARestoredLogKeepsItsHeadingsAndALaterReadingGivesThePlace() throws {
        func events(_ value: String) -> PlayerScreen {
            PlayerScreen(rows: [(0.4, 0.6, 0.1, "EVENTS"), (0.1, 0.3, 0.2, "Frostfallen"), (0.8, 0.96, 0.2, value)])
        }
        var saved = RankLog()
        saved.take(events("Rank 44"), day: "2026-01-01")
        var fresh = RankLog()
        fresh.merge(saved)
        XCTAssertEqual(fresh.sections?["Frostfallen"], "EVENTS")
        // The same values again, now with a place: the day takes it and the page is told.
        XCTAssertNil(fresh.measurements[0].latitude)
        XCTAssertTrue(fresh.take(events("Rank 44"), day: "2026-01-01", latitude: 59.4, longitude: 13.5))
        XCTAssertEqual(fresh.measurements[0].latitude, 59.4)
        XCTAssertFalse(fresh.take(events("Rank 44"), day: "2026-01-01", latitude: 10, longitude: 10))
        // A line first read without its heading is told as changed when the heading is learnt.
        var bare = RankLog()
        bare.take(PlayerScreen(rows: [(0.4, 0.6, 0.1, "EVENTS"), (0.1, 0.3, 0.2, "Frostfallen"), (0.8, 0.96, 0.2, "Rank 44")]), day: "2026-01-01")
        var file = try JSONSerialization.jsonObject(with: JSONEncoder().encode(bare)) as! [String: Any]
        file["sections"] = nil
        bare = try JSONDecoder().decode(RankLog.self, from: JSONSerialization.data(withJSONObject: file))
        XCTAssertNil(bare.sections)
        XCTAssertTrue(bare.take(events("Rank 44"), day: "2026-01-01"))
        XCTAssertEqual(fresh.measurements[0].latitude, 59.4)
    }
}
