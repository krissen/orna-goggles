// Decides, from what the tracker read, which name is offered to the keyboard and what the player is told.

import Foundation

public struct Announcer {
    /// The name under the template, as a notice's title gives it; empty when the item on screen cannot be assessed.
    public private(set) var name = ""
    /// What the keyboard shows and a tap inserts, and the title of a notice: the template's name where the quality is
    /// known, else the name as the screen has it, quality word and all, which says more than a name without either.
    public private(set) var insert = ""
    /// What became of the item last seen; nil before any.
    public private(set) var outcome: ItemOutcome?
    /// True while the item on screen has no exact quality, so that its rows are read more often.
    public private(set) var searching = false
    /// A name the player chose from the item list; held until another item is read.
    public private(set) var chosen: String?
    /// What the keyboard is handed.
    public var offered: String { chosen ?? insert }
    /// The tracker's count of held items, now and when the name was chosen.
    private var seen = 0, chosenAt = 0
    private var lastUnknown = ""
    /// The item that the last reading found no quality for, though the catalog has its stats: told at the next one.
    private var unsure = ""
    /// True until that item has been read again, which a still screen must be made to do.
    public var doubtful: Bool { !unsure.isEmpty }
    private var lastHeld = 0
    /// The last notice asked for the scroll to Slots and said nothing else of the stats.
    private var asked = false

    public init() {}

    public mutating func choose(_ name: String) { (chosen, chosenAt) = (name, seen) }

    /// Begins again, with a new tracker: nothing is held but a chosen name.
    public mutating func restart() {
        let kept = chosen
        self = Announcer()
        chosen = kept
    }

    public struct Notice: Equatable {
        public let title: String
        public let detail: String
        public init(title: String, detail: String) { (self.title, self.detail) = (title, detail) }
    }

    /// What is said of an item whose name has letters that no English name has.
    public static var foreignName: Notice {
        Notice(title: String(localized: "Name not in English"),
               detail: String(localized: "Goggles only knows the English names. An item with a quality keeps the name it had when you found it."))
    }

    /// `items` is the tracker's count of held items. `still` is a picture that no second reading follows: a screenshot.
    /// Nil when there is nothing new to tell.
    public mutating func take(_ reading: Tracker.Reading, items: Int, template: String, quality: QualityChoice = .lowest,
                              still: Bool = false) -> Notice? {
        seen = items
        let doubted = unsure
        unsure = ""
        if items != chosenAt { chosen = nil }
        if let scan = reading.scan {
            // A celestial weapon has nothing to find out, so nothing asks for a scroll through its Titan pieces.
            let open = !scan.result.exact && !scan.item.celestial
            searching = open
            lastUnknown = ""
            // An item no single quality explains is adorned or misread: the template shows "?" for it.
            let new = NameTemplate.render(template, scan: scan, quality: quality)
            // Kept also when nothing is told. No item has a quality below zero, so such a number is no quality.
            let known = scan.item.celestial || scan.result.exact && scan.result.range.lowerBound >= 0
            insert = known ? new : scan.screen.displayName
            // A template of nothing but the quality must still leave a name for an item without one.
            if insert.isEmpty { insert = scan.item.name }
            outcome = scan.item.celestial ? .celestial : known ? .assessed : reading.slotsKnown ? .unexplained : .scroll
            // Reading the slot count ends the scroll: the player is told the outcome either way.
            let slotsRead = reading.slotsRead
            // Another item with the same name is announced too: without that it looks unread.
            // So does a Slots with nothing filled, after the scroll was all that was asked for.
            guard new != name || items != lastHeld || (open && (slotsRead || asked && reading.slotsKnown)) else { return nil }
            (name, lastHeld) = (new, items)
            // A rejected reading can hold one value, and one above the cap says more than that nothing fits.
            let range = scan.result.range
            let found = range.count == 1 ? "\(range.lowerBound)%" : "\(range.lowerBound)–\(range.upperBound)%"
            // Stats above the cap are those of an adorned item: what it wears is counted in them.
            // Looked up in the app's catalog. Under `swift test` there is none, and the English key is the text.
            // No item has a quality below zero: such a number is a fault of the reading or the solving, and is not told.
            let problem = range.lowerBound < 0 ? String(localized: "The stats give no quality an item can have.")
                : range.lowerBound > ItemScreen.qualityCap ? String(localized: "The stats give \(found), more than any item has, so it is adorned.")
                : range.count == 1 ? String(localized: "The quality is not certain (found \(found)).")
                : String(localized: "No single quality fits (\(found)).")
            let level = String(scan.screen.level)
            // Before Slots is read, the stats of an adorned item say nothing of its quality, and neither does a number below zero.
            asked = open && !reading.slotsKnown && (range.lowerBound < 0 || reading.adorned)
            let told = scan.item.celestial
                ? String(localized: "Level \(level). Celestial weapons have no quality.")
                : scan.result.exact
                ? String(localized: "\(scan.screen.displayName), level \(level)")
                    + (scan.screen.rating == nil ? "" : scan.ratingAgrees == false
                        ? String(localized: ", from the game's rating. The stats give another quality.") : String(localized: ", from the game's rating"))
                : slotsRead ? String(localized: "The adornments were read. \(problem) A row may have been missed: scroll through them again, slowly.")
                : asked ? String(localized: "Scroll slowly down to Slots under DETAILS.")
                : reading.slotsKnown ? problem
                : range.lowerBound > ItemScreen.qualityCap ? String(localized: "\(problem) Scroll slowly down to Slots under DETAILS.")
                : String(localized: "\(problem) If it is adorned, scroll slowly down to Slots under DETAILS.")
            return Notice(title: insert, detail: scan.dropped == nil ? told
                // The line with the level comes without a stop.
                : (told.hasSuffix(".") ? told : told + ".") + " " + String(localized: "Assessed as \(scan.item.name)."))
        }
        // An item screen that cannot be assessed must not leave the previous item's name to insert.
        if reading.lost {
            (name, insert, searching, outcome) = ("", "", false, .unread)
        } else if let screen = reading.screen, screen.displayName != lastUnknown {
            let found: ItemOutcome = screen.random ? .random : reading.listed == nil ? .unlisted : .unassessable
            // A page read half drawn lacks the stats that give the quality. The other outcomes follow from the name.
            if !still, found == .unassessable, reading.listed?.stats.isEmpty == false, doubted != screen.displayName {
                unsure = screen.displayName
                return nil
            }
            (name, searching, lastUnknown, outcome) = ("", false, screen.displayName, found)
            insert = screen.displayName
            if found == .unlisted, Catalog.bundled.isForeign(screen.displayName) { return Self.foreignName }
            let why = switch outcome {
            case .random: String(localized: "A randomly generated item cannot be assessed.")
            case .unlisted: String(localized: "Not in the catalog.")
            default: reading.listed?.stats.isEmpty == true ? String(localized: "The catalog has no stats for this item.")
                : String(localized: "No stat on the screen gives a quality.")
            }
            return Notice(title: insert, detail: why)
        }
        return nil
    }
}
