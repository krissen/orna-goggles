import CoreGraphics
import Foundation

/// What the game's Kingdom War page shows, put together from one or more screens of it.
///
/// The page lists the battles as pairs around a "VS": the attacker on the left, the defender on the right.
/// A fought pair has a REPLAY button, and the name of its loser is dimmed. The Attack list is headed by
/// the player's own kingdom and the Defense list by the other one, so the heading tells which list a pair is in.
public struct War: Equatable, Codable {
    public enum Winner: String, Codable { case attacker, defender }
    public enum List: String, Codable { case attack, defence }

    public struct Battle: Equatable, Codable {
        public var attacker, defender: String
        /// The kingdom named above the list the pair was read in, when that line was on the screen.
        public var title: String?
        /// The list the heading told, kept from the first change of the kingdoms' names that follows.
        public var list: List?
        public var fought = false
        public var winner: Winner?
        /// True when a list's bottom has been seen under this pair. The pair carries it and not its list,
        /// which a capture started down a list learns only later.
        var bottom: Bool?
        /// True when the pair right above this one in its list has been read: seen on one screen with no card between.
        var follows: Bool?
        /// Every reading of the two names and how often each was seen. Nil in wars saved before this was kept.
        var seen: Readings?
    }

    struct Readings: Equatable, Codable { var attacker, defender: [String: Int] }

    /// One line of text on the screen: its middle (0 to 1 from the left and from the top), how light the
    /// text is (0 to 1) and what it says.
    public typealias Row = (x: Double, y: Double, light: Double, text: String)
    /// The lines of one screen, and the moment it was shown when that is known.
    public typealias Screen = (rows: [Row], taken: Date?)

    /// The pairs the player has removed, which no later reading brings back. Nil where none are.
    var removed: [Battle]?

    /// The two kingdoms as the top of the page names them: the player's own on the left.
    public var ours, theirs: String?
    /// The word the page gives a finished war: VICTORY, DEFEAT or DRAW.
    public var outcome: String?
    public private(set) var battles: [Battle] = []
    /// The classes read in lines that say "Level 250 <class>", by their letters. The Defense list gives the class alone.
    private var classes: Set<String>?
    /// The lists that have been read to their ends.
    public var ended: Set<List> {
        Set(battles.filter { $0.bottom == true }.compactMap(list))
    }

    public init() {}
    /// A war of these pairs alone, to hold against another.
    init(of battles: [Battle]) { self.battles = battles }

    /// Both lists have been read to their ends and have as many pairs, as a war's do.
    public var isComplete: Bool { ended.count == 2 && isEven }

    /// How many pairs each list has in the game, as far as they are read. A duel stands in both lists, so a pair that
    /// the player removed counts while the other list still has its duel: it was read, and is not missing.
    public var sizes: (attack: Int, defence: Int) {
        let lists = battles.map(list)
        func size(_ list: List) -> Int {
            let gone = (removed ?? []).filter { pair in
                pair.list == list && zip(battles, lists).contains {
                    $1 != nil && $1 != list && Self.same($0.attacker, pair.defender) && Self.same($0.defender, pair.attacker)
                }
            }
            return lists.count { $0 == list } + gone.count
        }
        return (size(.attack), size(.defence))
    }
    /// Whether the lists are as long, as a war's are: every war in the owner's logs that was read to both ends has each
    /// of its duels in both lists, 8 to 13 of them. Lists of different lengths lack a pair, or have one that is none.
    var isEven: Bool { sizes.attack == sizes.defence }
    /// How many pairs the player has removed.
    public var removedCount: Int { removed?.count ?? 0 }

    /// The duels that stand otherwise than in an earlier reading of the same war, by place: a pair keeps its own.
    func outcomesChanged(since old: War) -> [Int] {
        zip(old.battles, battles).enumerated().filter { Self.same($1.0.attacker, $1.1.attacker) && ($1.0.fought != $1.1.fought || $1.0.winner != $1.1.winner) }.map(\.offset)
    }

    /// The places of the pairs that a screen shows.
    func places(on rows: [Row]) -> Set<Int> {
        var screen = self
        screen.battles = []
        screen.read(rows)
        return Set(screen.battles.compactMap(index))
    }

    /// The shape of the phone that every distance on the page was measured on, as shares of its height.
    private static let phone = 2622.0 / 1206
    /// How many such screens a picture is tall: 1 for a phone's screen, more for a whole page in one picture.
    public static func screens(width: Int, height: Int) -> Double {
        let screens = Double(height) / (Double(width) * phone)
        return screens > 1.02 ? screens : 1
    }
    /// What carries that number beside the rows of a taller picture.
    private static let lengthLine = "⇕"
    /// The rows of a picture taller than a phone's screen, placed by its width as a screen's are: a whole page in one
    /// picture is then read as the screens of it would be.
    public static func page(_ rows: [Row], width: Int, height: Int) -> [Row] {
        let screens = screens(width: width, height: height)
        guard screens > 1 else { return rows }
        return rows.map { (x: $0.x, y: $0.y * screens, light: $0.text == heightLine ? $0.light * screens : $0.light, text: $0.text) }
            + [(x: 0.5, y: 0, light: screens, text: lengthLine)]
    }

    /// Words of the page that are no names; the second row is the kingdom's menu above the page.
    private static let words: Set<String> = ["VS", "REPLAY", "KING", "QUEEN", "HOLD TO BATTLE", "Chat",
                                              "Hall", "War", "Raids", "Gauntlet", "Research", "Admin", frameLine, heightLine,
                                             tabMark(.attack), tabMark(.defence), tabMark(.attack, carried: true), tabMark(.defence, carried: true), lengthLine]
    /// What stands for a frame's line among the lines of text of a screen.
    private static let frameLine = "———"
    public static func frameLine(at y: Double) -> Row { (x: 0.5, y: y, light: 0, text: frameLine) }
    /// What carries how tall the text of a "VS" or "REPLAY" is, as a share of the screen's height, beside its row:
    /// the unit that places on a card are measured in, which follows the page and not the screen.
    private static let heightLine = "↕"
    public static func textHeight(_ height: Double, of anchor: Row) -> Row { (x: anchor.x, y: anchor.y, light: height, text: heightLine) }
    /// What stands for the chosen tab among the lines of a screen: seen in its picture, or carried from the screen before.
    private static func tabMark(_ list: List, carried: Bool = false) -> String { (carried ? "↪" : "⇥") + list.rawValue }
    static func marked(_ rows: [Row], carried: Bool = false) -> List? {
        [List.attack, .defence].first { list in rows.contains { $0.text == tabMark(list, carried: carried) } }
    }
    /// A tab carried from the screen before is not on this one, though its mark has the same letters.
    private static func isTab(_ row: Row) -> Bool { marked([row], carried: true) == nil && ["Attack", "Defense"].contains { same($0, row.text, cut: false) } }
    /// The chosen tab's button is filled. Measured on five recordings: 44 to 79 of 255 light where chosen and 17 to
    /// 35 where not, never less than 2 times as light, the page dimmed or not.
    private static let filled = 1.6
    private static let fill = 40.0
    /// What the picture adds to the lines of text of a screen: the frames' lines and the chosen tab.
    public static func marks(_ rows: [Row], in grey: [UInt8], width: Int, height: Int) -> [Row] {
        let screens = screens(width: width, height: height)
        var marks = lines(in: grey, width: width, height: height, screens: screens).map(frameLine(at:))
        let tabs = ["Attack", "Defense"].compactMap { word in rows.first { same($0.text, word, cut: false) } }
        if tabs.count == 2 {
            let light = tabs.map { Double(tabGrey(x: $0.x, y: $0.y, in: grey, width: width, height: height, screens: screens)) }
            if light.max()! >= fill, light.max()! > light.min()! * filled { marks.append((x: 0.5, y: tabs[0].y, light: 0, text: tabMark(light[0] > light[1] ? .attack : .defence))) }
        }
        return marks
    }
    /// How light the text in a box is, 0 to 1: the mean of the lightest tenth of its pixels, so that the dark ground
    /// does not count. `box` is in parts of the picture from its foot, as Vision gives it; `grey` has a byte a pixel,
    /// the top row first.
    public static func lightness(of box: CGRect, in grey: [UInt8], width: Int, height: Int) -> Double {
        let rect = CGRect(x: box.minX * Double(width), y: box.minY * Double(height), width: box.width * Double(width), height: box.height * Double(height))
            .integral.intersection(CGRect(x: 0, y: 0, width: width, height: height))
        guard rect.width >= 1, rect.height >= 1 else { return 0 }
        var counts = [Int](repeating: 0, count: 256)
        for y in Int(rect.minY)..<Int(rect.maxY) {
            let start = (height - 1 - y) * width
            for byte in grey[(start + Int(rect.minX))..<(start + Int(rect.maxX))] { counts[Int(byte)] += 1 }
        }
        let tenth = max(Int(rect.width) * Int(rect.height) / 10, 1)
        var (left, sum, value) = (tenth, 0, 255)
        while left > 0 {
            let taken = min(left, counts[value])
            (left, sum, value) = (left - taken, sum + taken * value, value - 1)
        }
        return Double(sum) / Double(tenth) / 255
    }

    /// The Gauntlet, the kingdom's dungeon, sets its fights out as the war page does, and numbers their floors.
    public static func isGauntlet(_ lines: [String]) -> Bool { lines.contains { $0.hasPrefix("FLOOR:") } }
    public static func isAnchor(_ text: String) -> Bool { text == "VS" || text == "REPLAY" }
    /// A text by its letters and digits, small and without accents: the reader mistakes signs and accents most.
    static func letters(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber }
    }
    /// A name is dimmed when it is this much darker than the other name of its pair. Measured on screenshots
    /// and on frames of a recording: a dimmed name is at most 0.53 of the other one, two undimmed at least 0.88.
    private static let dimmed = 0.7
    /// Above this no name is read on a screen that follows one with the tabs. The page goes in under the status bar at
    /// 0.071, and a name half hidden there is misread into another. Measured with tools/war_names.swift --edge on nine
    /// recordings: the five misread so stand at most 0.0741 down, and 118 of 119 real pairs lie whole under 0.075.
    private static let pageTop = 0.075
    /// The next pair's name is nearer than this under a pair's. Measured on twelve recordings with tools/war_names.swift
    /// --strays: 0.087 to 0.105 of the height, and 0.177 or more with a card between that was not read.
    static let cardBelow = 0.13
    /// Two texts are at the same height when their middles are this close. Measured on the same frames: the
    /// lines of the two players of a pair are at most 0.007 apart, a player's own lines at least 0.010.
    private static let level = 0.008

    /// The lines of a screen that the app's own notice covers down to `end`, without a pair that reaches under it: its name
    /// may be hidden, and its class would be taken for one. It is left out whole, to be read at a later stop.
    public static func uncovered(_ rows: [Row], below end: Double) -> [Row] {
        var end = end
        var covered = Set<Int>()
        for (at, row) in rows.enumerated().sorted(by: { $0.element.y < $1.element.y }) {
            // The lines of one player are closer than this, and the two players' at one height closer still.
            let player = (row.x < 0.4 || row.x > 0.6) && ![frameLine, heightLine].contains(row.text) && !isHeading(row.text) && !isTab(row)
            if row.y < end { covered.insert(at) } else if player, row.y - end < 0.03 { covered.insert(at) } else { continue }
            if player { end = max(end, row.y) }
        }
        return rows.enumerated().filter { !covered.contains($0.offset) || marked([$0.element]) != nil }.map(\.element)
    }

    /// How light a tab's button is (0 to 255) beside its word at `x`, `y` (0 to 1 from the left and from the top):
    /// the middle value of two patches clear of the word and inside the button.
    public static func tabGrey(x: Double, y: Double, in grey: [UInt8], width: Int, height: Int, screens: Double = 1) -> Int {
        var values: [UInt8] = []
        for side in [-0.13, 0.09] {
            let across = max(Int((x + side) * Double(width)), 0) ..< min(Int((x + side + 0.04) * Double(width)), width)
            let half = 0.006 * Double(height) / screens
            let down = max(Int(y * Double(height) - half), 0) ..< min(Int(y * Double(height) + half), height)
            for row in down { for column in across { values.append(grey[row * width + column]) } }
        }
        return values.isEmpty ? 0 : Int(values.sorted()[values.count / 2])
    }

    /// The War page's heading, also with punctuation read after it, as in "KINGDOM WAR-", and nothing looser.
    public static func isHeading(_ text: String) -> Bool {
        var text = text[...]
        while let last = text.last, last.isPunctuation || last.isWhitespace { text.removeLast() }
        return text == "KINGDOM WAR"
    }

    static func showsTabs(_ rows: [Row]) -> Bool { rows.contains(where: isTab) }
    static func chosenTab(_ rows: [Row]) -> List? { marked(rows) }
    static func carried(_ list: List) -> Row { (x: 0.5, y: 0, light: 0, text: tabMark(list, carried: true)) }

    /// The thin light lines across the screen, from the top (0 to 1): the game frames each list, and the
    /// frame's bottom comes under its last pair. `grey` is the picture, one byte a pixel, the top row first.
    /// Measured: a frame's line is 3 to 5 pixels thick and at least 40 of 255 light, with black (at most 1)
    /// on both sides of it.
    public static func lines(in grey: [UInt8], width: Int, height: Int, screens: Double = 1) -> [Double] {
        // Only the parts that the three round buttons over the foot of the page leave free, inside the frame's
        // rounded corners: a list often comes to rest with its bottom line behind them.
        let across = [6..<11, 29..<41, 59..<71, 89..<94].flatMap { width * $0.lowerBound / 100 ..< width * $0.upperBound / 100 }
        func share(_ y: Int, _ holds: (UInt8) -> Bool) -> Double {
            Double(across.reduce(0) { $0 + (holds(grey[y * width + $1]) ? 1 : 0) }) / Double(across.count)
        }
        let screen = Int(Double(height) / screens)
        let apart = max(2, screen / 250), thickest = max(1, screen / 300)
        var lines: [Double] = []
        var y = apart
        while y < height - apart {
            var end = y
            while end < height - apart, share(end, { $0 >= 30 }) >= 0.98 { end += 1 }
            if end > y, end - y <= thickest, share(y - apart, { $0 < 15 }) >= 0.98, share(min(end - 1 + apart, height - 1), { $0 < 15 }) >= 0.98 {
                lines.append(Double(y + end) / 2 / Double(height))
            }
            y = max(end, y + 1)
        }
        return lines
    }

    /// The order to file a batch of screens in. A screen that does not name the kingdoms stays with the named
    /// one it follows, since it is read into the newest war; those before the first named one go with that one.
    public static func filingOrder(_ screens: [Screen]) -> [Screen] {
        guard let first = screens.firstIndex(where: { $0.rows.contains { isHeading($0.text) } }) else { return screens }
        var screens = screens
        screens.insert(screens.remove(at: first), at: 0)
        return screens
    }

    /// The time left of the war in seconds, from "Ends: 20:48:07" beside the page's title. A finished war has none.
    static func timeLeft(_ rows: [Row]) -> TimeInterval? {
        guard let top = rows.first(where: { isHeading($0.text) }) else { return nil }
        return rows.lazy.filter { abs($0.y - top.y) < level }.compactMap { row in
            // The word is misread at the edge of the screen; the digits have to be there in full.
            guard let match = row.text.wholeMatch(of: #/\D*(\d{1,2}):([0-5]\d):([0-5]\d)/#),
                  let hours = Double(match.1), let minutes = Double(match.2), let seconds = Double(match.3), hours <= 24 else { return nil }
            return hours * 3600 + minutes * 60 + seconds
        }.first
    }

    /// What a line looks like by its text: "Level 250 <class>", a class alone as the Defense list has it, or
    /// "Ascension Level 60". Measured on the owner's readings, 99 of 100 lines under names look like one of them. A
    /// player's name may too, so where the line stands among the others of its block has the last word, in `names`.
    /// shortcut: the constellations are the seven seen there; a class of another one in the Defense list is known once the Attack list is read.
    private enum Detail { case level, kind, ascension }
    private func isClass(_ text: String) -> Bool {
        let last = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }.last
        return ["ursa", "hydrus", "ara", "dorado", "auriga", "corvus", "hercules"].contains(last) || classes?.contains(Self.letters(text)) == true
    }
    private func detail(_ text: String) -> Detail? {
        let words = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }
        guard let first = words.first else { return nil }
        if first.hasPrefix("ascension") { return .ascension }
        // The number may be read together with the word before it, and the edge of the screen may cut the first letter.
        let level = ["level", "evel"].contains(first.prefix(while: \.isLetter))
        if level, first.last?.isNumber == true || words.dropFirst().first?.first?.isNumber == true { return .level }
        return isClass(text) ? level ? .level : .kind : nil
    }

    /// Whether these are lines from under the names: "Ascension Level 60" is never a name, and "Level 250 <class>" on both
    /// sides is no duel. A level on one side alone may be a player's name.
    private static func isLevels(_ one: String, _ other: String) -> Bool {
        func level(_ text: String) -> Bool { text.firstMatch(of: #/^\W*(?i:ascension +)?(?i:l?evel) +\d/#) != nil }
        return [one, other].contains { $0.wholeMatch(of: #/\W*(?i:ascension +l?evel) +\d+\W*/#) != nil } || level(one) && level(other)
    }

    /// Where a line stands on its card, told by the card's "REPLAY", or on one without it by its "VS": true where a
    /// name stands, false further down, where the class does. Nil when neither is by it, when the line is above them,
    /// and on the two monarchs' card, whose titles push its "REPLAY" down to the class.
    /// Distances are in heights of that word's text. In them a name stands at most 0.7 under "REPLAY" and a class at
    /// least 1.2; under "VS" 1.3 and 1.75. A screen's text without a height counts as that of the phone measured on.
    private static func atNamePlace(_ line: Row, on rows: [Row]) -> Bool? {
        for (anchor, usual, above, below) in [("REPLAY", 0.0095, -1.0, 0.95), ("VS", 0.013, 0.25, 1.55)] {
            let near = rows.filter { $0.text == anchor }.map { at in
                (down: line.y - at.y, tall: rows.first { $0.text == heightLine && $0.x == at.x && $0.y == at.y }?.light ?? usual)
            }.filter { abs($0.down) < 5 * $0.tall }
            guard let at = near.min(by: { abs($0.down) < abs($1.down) }) else { continue }
            if rows.contains(where: { ["KING", "QUEEN"].contains($0.text) && abs(line.y - $0.y) < 4 * at.tall }) { return nil }
            let down = at.down / at.tall
            return down < above ? nil : down < below
        }
        return nil
    }

    /// The lines of two players that are at the same height, both given from the top. Each line is matched once
    /// and in order, or a name could be matched to a class line: as many as can be, and of those the nearest.
    private static func matched(_ left: [Row], _ right: [Row]) -> [(left: Row, right: Row)] {
        // The best that can be had from each line on, filled in from the bottom.
        var best = Array(repeating: Array(repeating: (count: 0, apart: 0.0), count: right.count + 1), count: left.count + 1)
        for i in left.indices.reversed() {
            for j in right.indices.reversed() {
                let apart = abs(left[i].y - right[j].y), rest = best[i + 1][j + 1]
                best[i][j] = [best[i + 1][j], best[i][j + 1], apart < level ? (rest.count + 1, rest.apart + apart) : rest]
                    .max { ($0.count, -$0.apart) < ($1.count, -$1.apart) }!
            }
        }
        var (i, j, pairs) = (0, 0, [(left: Row, right: Row)]())
        while i < left.count, j < right.count {
            if best[i][j] == best[i + 1][j] { i += 1 } else if best[i][j] == best[i][j + 1] { j += 1 } else {
                pairs.append((left[i], right[j]))
                (i, j) = (i + 1, j + 1)
            }
        }
        return pairs
    }

    /// Takes in one screen of the page. Returns how many pairs it read. The names in `kept` are never replaced by
    /// another reading, and `brought` is told how many names the two lists had differently and now share. `left` is
    /// told how many pairs were not taken because no line of theirs could be a name.
    @discardableResult public mutating func read(_ rows: [Row], keeping kept: Set<String> = [], brought: (Int) -> Void = { _ in }, left: (Int) -> Void = { _ in }, note: (String) -> Void = { _ in }) -> Int {
        settle()
        let top = rows.first { Self.isHeading($0.text) }
        // The header's "VS" is 0.09 of the height under the heading. When it is not read, the next one is that of
        // the player's own match, 0.39 down, and the opponent there is no kingdom.
        // A whole page in one picture is read once, and its header's "VS" was read on neither phone nor Mac in the pictures
        // of 2026-12-31: there the names are taken where they stand without it.
        let long = rows.contains { $0.text == Self.lengthLine }
        if let top, let versus = rows.filter({ $0.text == "VS" && $0.y > top.y && $0.y < top.y + 0.15 }).min(by: { $0.y < $1.y })?.y ?? (long ? top.y + 0.09 : nil) {
            let names = rows.filter { $0.y > versus && $0.y < versus + 0.05 && $0.text.contains(where: \.isLetter) }
            // A name cut off never takes the place of the whole one.
            func whole(_ held: String?, _ read: String) -> String {
                guard let held, Self.letters(held).count > Self.letters(read).count, Self.letters(held).hasPrefix(Self.letters(read)) else { return read }
                return held
            }
            if let left = names.first(where: { $0.x < 0.5 }) { ours = whole(ours, left.text) }
            if let right = names.first(where: { $0.x >= 0.5 }) { theirs = whole(theirs, right.text) }
            // A war that is still going on has a countdown here, and its only such word is for the player's own match.
            if !rows.contains(where: { $0.text.hasPrefix("Ends") || $0.text == "YOUR MATCH" }),
               let word = rows.first(where: { ["VICTORY", "VICTORY!", "DEFEAT", "DRAW"].contains($0.text) }) { outcome = word.text.replacingOccurrences(of: "!", with: "") }
        }

        // The buttons of the two lists are misread when the edge of the screen cuts them, and are not a pair of players then.
        let tabs = rows.filter(Self.isTab).map(\.y).max()
        if top != nil, tabs == nil { return 0 }
        // shortcut: the status bar and the round buttons are cut off by fixed shares of the height, measured on one phone; measure again if a screen of another shape misreads.
        let list = rows.filter { $0.y > (tabs ?? (Self.marked(rows, carried: true) == nil ? 0.09 : Self.pageTop)) && !Self.isTab($0) }
        // A player is a few lines on one side: the name, then class and levels close under it. Measured, their
        // middles are at most 0.32 or at least 0.70 from the left. The picture above a name is sometimes read as
        // text too, so the lines of a pair are those that both players have at the same height. The "VS" between
        // them is not always read, or is misread, and is not relied on.
        let foot = (rows.first { $0.text == Self.lengthLine }?.light ?? 1) - 0.125
        let players = list.filter { !Self.words.contains($0.text) && $0.y <= foot && $0.text.contains(where: \.isLetter) }
        func lines(_ side: [Row]) -> [Row] {
            side.sorted { $0.y < $1.y }.reduce(into: []) { lines, row in
                guard let last = lines.last, row.y - last.y < Self.level else { return lines.append(row) }
                // A line read in two pieces. Without a space it is no longer than the whole line, which wins a tie in `agree`.
                lines[lines.count - 1].text = last.x < row.x ? last.text + row.text : row.text + last.text
            }
        }
        let matched = Self.matched(lines(players.filter { $0.x < 0.4 }), lines(players.filter { $0.x > 0.6 }))
        var blocks = matched.reduce(into: [[(left: Row, right: Row)]]()) { blocks, line in
            if let last = blocks.last?.last, line.left.y - last.left.y < 0.03 { blocks[blocks.count - 1].append(line) } else { blocks.append([line]) }
        }
        // A block at the top with fewer lines than the others has its names above the edge of the screen.
        let sizes = Dictionary(grouping: blocks, by: \.count).max { ($0.value.count, $0.key) < ($1.value.count, $1.key) }?.key ?? 1
        if let first = blocks.first, first.count < sizes { blocks.removeFirst() }
        let levelAndClass = #/^\W*[Ll]?evel \d+ (.*\w.*)$/#
        for line in players {
            if let match = line.text.firstMatch(of: levelAndClass) { classes = (classes ?? []).union([Self.letters(String(match.1))]) }
        }
        var unnamed = 0
        /// Looked for among all lines of the list: those of the lowest pair may lie below where names are taken.
        func classed(_ name: Row) -> Bool {
            list.contains { detail($0.text) != nil && abs($0.x - name.x) < 0.1 && (0.005..<0.04).contains($0.y - name.y) }
        }
        /// The names of a block: the line above its class line, whatever the names look like. The last line that looks like
        /// a class is that one, so a name that looks like one stands above it. Nil when the block cannot tell its names.
        func names(_ block: [(left: Row, right: Row)]) -> (left: Row, right: Row)? {
            func last(_ kinds: [Detail]) -> Int? { block.lastIndex { [detail($0.left.text), detail($0.right.text)].contains { $0.map(kinds.contains) == true } } }
            if let at = last([.level, .kind]) {
                // In the Defense list the class alone stands under the names, and it may be one not known yet. A full row
                // above such a line is the names, unless it is a level with a class or a class that is known.
                if sizes == 2, at == block.count - 2, detail(block[at + 1].left.text) != .ascension, detail(block[at + 1].right.text) != .ascension,
                   Self.atNamePlace(block[at].left, on: list) == true
                    || ![block[at].left.text, block[at].right.text].contains(where: { isClass($0) || $0.wholeMatch(of: levelAndClass) != nil }) { return block[at] }
                if at > 0 { return block[at - 1] }
                // Nothing but a name has a line under it and no number: a class alone is the last line of its block.
                return block.count > 1 && last([.level]) == nil ? block[0] : nil
            }
            // The class line was not read, or not told by its text: the name is at most two above the ascension level.
            if let at = last([.ascension]) { return block.count > 1 ? block[max(at - 2, 0)] : nil }
            // A line alone may be a name or the class under it. It is not taken when it stands where a class does,
            // or when nothing tells where it stands and the other pairs have more lines.
            if block.count == 1 {
                let place = Self.atNamePlace(block[0].left, on: list)
                // With nothing to tell it, the page must: a class under it or the list's own frame. Another app's banner is
                // a title and a time, alone too.
                let framed = rows.contains { $0.text == Self.frameLine && (0.04..<0.08).contains($0.y - block[0].left.y) }
                if place == false || place == nil && !framed && !classed(block[0].left) && !classed(block[0].right) {
                    unnamed += 1
                    return nil
                }
            }
            // A line more than the others have is text from the pictures: the name is the one that stands where a name does.
            if block.count > 1, let name = block.first(where: { Self.atNamePlace($0.left, on: list) == true }) { return name }
            return block[max(block.count - sizes, 0)]
        }
        var pairs: [Battle] = []
        var title: String?
        // Without the tabs under it, the frame around the player's own match looks like the end of a list.
        let lines = tabs == nil && rows.contains { $0.text == "YOUR MATCH" } ? [] : rows.filter { $0.text == Self.frameLine }.map(\.y)
        var above: Double?
        for block in blocks {
            guard let (name, other) = names(block) else { continue }
            if pairs.isEmpty, let tabs {
                title = list.filter { $0.y < name.y - 0.02 && $0.y < tabs + 0.1 && !Self.words.contains($0.text) }.min { $0.y < $1.y }?.text
            }
            var battle = Battle(attacker: name.text, defender: other.text)
            // Only a fought pair has a winner, and only the button says that it was fought: something over the screen
            // can darken a name, and a winner once taken is never unsaid.
            battle.fought = list.contains { $0.text == "REPLAY" && abs($0.y - name.y) < 0.035 }
            if battle.fought, name.light < other.light * Self.dimmed { battle.winner = .defender }
            if battle.fought, other.light < name.light * Self.dimmed { battle.winner = .attacker }
            // Measured from a name down to its list's bottom: 0.053 to 0.066 of the height; the pair above is another 0.085 or more away.
            if lines.contains(where: { (0.04..<0.08).contains($0 - name.y) }) { battle.bottom = true }
            if let above, name.y - above < Self.cardBelow { battle.follows = true }
            above = name.y
            pairs.append(battle)
        }
        // A removed pair is not taken again. The list's end that stood under it stands under the one above.
        pairs = pairs.reduce(into: []) { kept, pair in
            if !(removed ?? []).contains(where: { Self.same($0.attacker, pair.attacker) && Self.same($0.defender, pair.defender) }) { kept.append(pair) }
            else if pair.bottom == true, !kept.isEmpty { kept[kept.count - 1].bottom = true }
        }
        // The topmost pair of a screen without the tabs can be half hidden, and both its names misread. When the pair right
        // above the next one has been read before, this is that one, and no new pair.
        if tabs == nil, pairs.count > 1, index(of: pairs[0]) == nil, pairs[1].follows == true, let next = index(of: pairs[1]), battles[next].follows == true {
            pairs.removeFirst()
            note("war: the topmost pair is no reading of the one that stands there, not taken")
        }
        // The pairs of one screen are in one list, so a screen without the heading takes it from a pair read before.
        let known = title ?? pairs.compactMap { pair in battles.first { Self.same($0.attacker, pair.attacker) || Self.same($0.defender, pair.defender) }?.title }.first
        let listed = pairs.compactMap { pair in battles.first { Self.same($0.attacker, pair.attacker) || Self.same($0.defender, pair.defender) }?.list }.first
        // The chosen tab says which list is on the screen. Without it in view: the heading, a player already placed,
        // and only then the tab seen on the screen before, since the player may have changed lists between the two.
        let chosen = Self.marked(rows), carried = Self.marked(rows, carried: true)
        let heading = title.flatMap { headed(Battle(attacker: "", defender: "", title: $0)) }
        let player = pairs.compactMap { self.list(of: $0) }.first
        for var pair in pairs {
            (pair.title, pair.list) = (known, chosen ?? listed ?? (heading == nil ? player ?? carried : nil))
            take(pair, tabbed: chosen != nil)
        }
        if !pairs.isEmpty {
            let other = heading ?? player
            if let chosen, let other, other != chosen { note("war: the tab says otherwise than the heading or a known player, the tab taken") }
            if chosen == nil, let carried, let other, other != carried { note("war: the tab seen before says otherwise than the heading or a known player, not taken") }
            if chosen != nil { note("war: \(pairs.count) pairs placed by the tab") }
            else if heading != nil { note("war: \(pairs.count) pairs placed by the heading") }
            else if player ?? listed != nil { note("war: \(pairs.count) pairs placed by a known player") }
            else if carried != nil { note("war: \(pairs.count) pairs placed by the tab seen on the screen before") }
            else { note("war: \(pairs.count) pairs left without a list") }
        }
        // The header without its heading, under a banner for one, reads as a duel between the two kingdoms.
        if let ours, let theirs { battles.removeAll { Self.same($0.attacker, ours) && Self.same($0.defender, theirs) } }
        brought(agree(keeping: kept))
        left(unnamed)
        return pairs.count
    }

    /// The list whose end this screen shows, when it is known which one that is.
    func end(of rows: [Row]) -> List? {
        pairs(on: rows).first { $0.bottom == true }.flatMap(index).flatMap { list(of: battles[$0]) }
    }

    /// The pairs of one screen alone, read with what is known of the war.
    func pairs(on rows: [Row]) -> [Battle] {
        var screen = self
        screen.battles = []
        screen.read(rows)
        return screen.battles
    }

    /// How many pairs are in no known list.
    public var unplaced: Int { battles.count { list(of: $0) == nil } }

    /// Writes every name anew, the kingdoms' and the players'.
    public mutating func rename(_ spell: (String) -> String) {
        settle()
        (ours, theirs) = (ours.map(spell), theirs.map(spell))
        for at in battles.indices { (battles[at].attacker, battles[at].defender) = (spell(battles[at].attacker), spell(battles[at].defender)) }
        setRemoved((removed ?? []).map { pair in
            var pair = pair
            (pair.attacker, pair.defender) = (spell(pair.attacker), spell(pair.defender))
            return pair
        })
    }

    /// Takes a pair out of the war for good.
    mutating func remove(_ line: Line) {
        guard let at = lines.firstIndex(of: line) else { return }
        setRemoved((removed ?? []) + [drop(at)])
    }

    /// Every change of the removed pairs goes here: one pair is kept once, known by its names as `read` knows it, or its
    /// list would count one too many.
    private mutating func setRemoved(_ pairs: [Battle]) {
        let once = pairs.reduce(into: [Battle]()) { kept, pair in
            guard let at = kept.firstIndex(where: { Self.same($0.attacker, pair.attacker) && Self.same($0.defender, pair.defender) }) else { return kept.append(pair) }
            kept[at].list = kept[at].list ?? pair.list
        }
        removed = once.isEmpty ? nil : once
    }

    /// Takes out the pairs that are no duel, and says how many: a later reading of the same screen may bring them back.
    mutating func dropMisread() -> Int {
        let places = misread()
        for at in places.reversed() { drop(at) }
        return places.count
    }

    @discardableResult private mutating func drop(_ at: Int) -> Battle {
        // Kept as they are: another pair may have its list from a player of this one.
        for (other, list) in battles.map(list).enumerated() { battles[other].list = list }
        let pair = battles.remove(at: at)
        // It may have been the one above another, which then has none that is known.
        for other in battles.indices { battles[other].follows = nil }
        // shortcut: the pair read before is taken for the one above; the next reading of the list's end puts it right.
        if pair.bottom == true, at > 0, battles[at - 1].list == pair.list { battles[at - 1].bottom = true }
        return pair
    }

    /// Puts a pair in the list the player names.
    mutating func move(_ line: Line, to list: List) {
        if let at = lines.firstIndex(of: line) { battles[at].list = list }
    }

    /// Stores the list of each pair that its heading tells as the kingdoms are named now. Called before their
    /// names change: a heading need not match the new name, and a new screen may misread it.
    private mutating func settle() {
        for at in battles.indices where battles[at].list == nil { battles[at].list = headed(battles[at]) }
    }

    private func headed(_ battle: Battle) -> List? {
        guard let title = battle.title, let ours, let theirs else { return nil }
        func shared(_ name: String) -> Int {
            let a = title.uppercased().filter(\.isLetter), b = name.uppercased().filter(\.isLetter)
            return zip(a, b).prefix { $0 == $1 }.count
        }
        return shared(ours) == shared(theirs) ? nil : shared(ours) > shared(theirs) ? .attack : .defence
    }

    /// Writes the names the way the rosters have them: the kingdoms by the rosters' kingdoms, and each player
    /// by the roster of the player's own kingdom. A name is taken for one in a roster when it has the same
    /// letters and digits, give or take a misread letter in six. The names in `kept` stay as they are.
    public mutating func spell(by rosters: [String: [String]], keeping kept: Set<String> = []) {
        func pick(_ name: String, among names: [String]) -> String {
            if kept.contains(name) { return name }
            let letters = Self.letters(name)
            return names.first { Self.letters($0) == letters } ?? names.first { Self.same($0, name, cut: false) } ?? name
        }
        settle()
        let lists = battles.map(list)
        (ours, theirs) = (ours.map { pick($0, among: rosters.keys.sorted()) }, theirs.map { pick($0, among: rosters.keys.sorted()) })
        let own = Self.roster(ours, in: rosters) ?? [], foe = Self.roster(theirs, in: rosters) ?? []
        for (at, list) in lists.enumerated() where list != nil {
            battles[at].attacker = pick(battles[at].attacker, among: list == .attack ? own : foe)
            battles[at].defender = pick(battles[at].defender, among: list == .attack ? foe : own)
        }
    }

    /// A kingdom's players, found by the letters and digits of its name: the player may have corrected the name to other
    /// capitals or signs than the rosters have. Nil when it is in none. No other kingdom's name is near enough to do.
    static func roster(_ kingdom: String?, in rosters: [String: [String]]) -> [String]? {
        guard let kingdom else { return nil }
        let letters = letters(kingdom)
        let alike = rosters.keys.filter { $0 == kingdom || !letters.isEmpty && Self.letters($0) == letters }.sorted()
        return alike.isEmpty ? nil : alike.flatMap { rosters[$0]! }
    }

    /// The tag in brackets that a name begins or ends with.
    static func tag(_ name: String) -> String? {
        name.firstMatch(of: #/^\[([^\[\]]{2,})\]|\[([^\[\]]{2,})\]$/#).flatMap { ($0.1 ?? $0.2).map(String.init) }
    }

    /// The names that carry a tag in brackets which another player of the war has too, with the brackets as they are there:
    /// "INR] Cedar" beside "[NR] Dogwood" is "[NR] Cedar". Both lists can have the one misreading, and no count tells it then.
    /// One of the two brackets has to be read as one, or a name that only begins with the letters would get them.
    mutating func mendTags(keeping kept: Set<String> = []) {
        let names = Set(battles.flatMap { [$0.attacker, $0.defender] })
        let tags = Set(names.compactMap(Self.tag)).sorted()
        guard !tags.isEmpty else { return }
        for at in battles.indices {
            for side in [\Battle.attacker, \Battle.defender] where !kept.contains(battles[at][keyPath: side]) {
                for tag in tags { battles[at][keyPath: side] = Self.mended(battles[at][keyPath: side], tag: tag) }
            }
        }
    }

    private static func mended(_ name: String, tag: String) -> String {
        let word = NSRegularExpression.escapedPattern(for: tag)
        for pattern in ["^([\\[({|Il1]?)\(word)([\\])}|.]{0,2})(?![A-Za-z0-9])", "(?<![A-Za-z0-9])([\\[({|Il1]?)\(word)([\\])}|.]{0,2})$"] {
            guard let match = try? NSRegularExpression(pattern: pattern).firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
                  let all = Range(match.range, in: name), let open = Range(match.range(at: 1), in: name), let close = Range(match.range(at: 2), in: name),
                  name[open] == "[" || name[open] == "(" || name[close].contains("]") || name[close].contains(")") else { continue }
            return name.replacingCharacters(in: all, with: "[\(tag)]")
        }
        return name
    }

    /// Adds a pair, or fills in what is known about it when it was read before. A player attacks once and
    /// defends once, so a pair that shares one name with an earlier one is that pair with the other name misread.
    /// The readings of the names are counted here, and `agree` chooses among them.
    private mutating func take(_ battle: Battle, tabbed: Bool = false) {
        guard let at = index(of: battle) else {
            // A line from under a name makes no player. Where the other name is of a pair already read, its reading counts.
            guard !Self.isLevels(battle.attacker, battle.defender) else { return }
            battles.append(battle)
            battles[battles.count - 1].seen = Readings(attacker: [battle.attacker: 1], defender: [battle.defender: 1])
            return
        }
        battles[at].fought = battles[at].fought || battle.fought
        battles[at].winner = battle.winner ?? battles[at].winner
        battles[at].title = battles[at].title ?? battle.title
        battles[at].list = tabbed ? battle.list : battles[at].list ?? battle.list
        battles[at].bottom = battle.bottom ?? battles[at].bottom
        battles[at].follows = battle.follows ?? battles[at].follows
        var seen = readings(at)
        seen.attacker[battle.attacker, default: 0] += 1
        seen.defender[battle.defender, default: 0] += 1
        battles[at].seen = seen
    }

    /// The name of a pair saved without its readings counts as read once.
    private func readings(_ at: Int) -> Readings {
        battles[at].seen ?? Readings(attacker: [battles[at].attacker: 1], defender: [battles[at].defender: 1])
    }

    /// Gives each player the reading seen most often in both lists together, the longest when two are seen as
    /// often: a name cut off or misread mostly comes out shorter. A pair of one list is that of the other when
    /// either name is the same, never by its place. Returns how many names the two lists had differently.
    /// A "_" between two letters is the exception: of the readings with the same letters, those with it count alone.
    /// It was not in 297 of 916 readings of two names that have it, and was made up in none of 13,900
    /// readings of 66 names. Two are read for one in 84, so the shorter is taken when they are seen as often. Any other
    /// sign is mostly read right, and the ones made up stand at the ends. Measured with tools/war_names.swift --signs.
    @discardableResult mutating func agree(keeping kept: Set<String>) -> Int {
        let lists = battles.map(list)
        var defences = battles.indices.filter { lists[$0] == .defence }
        var apart = 0, done: Set<Int> = []
        func choose(_ names: [String], _ counts: [[String: Int]]) -> String {
            if let name = names.first(where: kept.contains) { return name }
            let all = counts.reduce(into: [String: Int]()) { $0.merge($1, uniquingKeysWith: +) }
            guard let most = all.max(by: { ($0.value, $0.key.count, $1.key) < ($1.value, $1.key.count, $0.key) })?.key else { return names[0] }
            return all.filter { $0.key.contains(#/[\p{L}\p{N}]_+[\p{L}\p{N}]/#) && Self.letters($0.key) == Self.letters(most) }
                .max { ($0.value, $1.key.count, $1.key) < ($1.value, $0.key.count, $0.key) }?.key ?? most
        }
        // Those alike in both names first, so that a name cut short does not take another player's pair.
        for (both, at) in [true, false].flatMap({ both in battles.indices.map { (both, $0) } }) where lists[at] == .attack && !done.contains(at) {
            guard let found = defences.firstIndex(where: {
                let alike = (Self.same(battles[$0].defender, battles[at].attacker), Self.same(battles[$0].attacker, battles[at].defender))
                return both ? alike.0 && alike.1 : alike.0 || alike.1
            }) else { continue }
            let other = defences.remove(at: found)
            done.formUnion([at, other])
            guard battles[at].seen != nil || battles[other].seen != nil else { continue }
            let (mine, theirs) = (readings(at), readings(other))
            let attacker = choose([battles[at].attacker, battles[other].defender], [mine.attacker, theirs.defender])
            let defender = choose([battles[at].defender, battles[other].attacker], [mine.defender, theirs.attacker])
            apart += (battles[at].attacker == battles[other].defender ? 0 : 1) + (battles[at].defender == battles[other].attacker ? 0 : 1)
            (battles[at].seen, battles[other].seen) = (mine, theirs)
            (battles[at].attacker, battles[at].defender) = (attacker, defender)
            (battles[other].attacker, battles[other].defender) = (defender, attacker)
        }
        // A pair that only one list has, or whose list is not known, has its own readings alone.
        for at in battles.indices where !done.contains(at) {
            guard let seen = battles[at].seen else { continue }
            battles[at].attacker = choose([battles[at].attacker], [seen.attacker])
            battles[at].defender = choose([battles[at].defender], [seen.defender])
        }
        return apart
    }

    /// How another reading's duels stand to this one's: those that are in both, and those where one of the two players
    /// meets somebody else here. A player has one duel in a war and the other kingdom's players are in no other war of
    /// the player's own, so the first is of the same war and the second of another. The lists mirror each other.
    func duels(with other: War) -> (shared: Int, against: Int) {
        typealias Pair = (attacker: [Character], defender: [Character])
        func pair(_ battle: Battle) -> Pair { (Array(Self.letters(battle.attacker)), Array(Self.letters(battle.defender))) }
        let mine = (battles + (removed ?? [])).map(pair)
        var shared = 0, against = 0
        for duel in other.battles.map(pair) {
            func ends(_ a: Pair, _ b: Pair) -> Int { (Self.same(a.attacker, b.attacker) ? 1 : 0) + (Self.same(a.defender, b.defender) ? 1 : 0) }
            let most = mine.map { max(ends($0, duel), ends($0, (duel.defender, duel.attacker))) }.max() ?? 0
            if most == 2 { shared += 1 } else if most == 1 { against += 1 }
        }
        return (shared, against)
    }

    /// The places of pairs that are no duel: no list has them mirrored, and either their two names each have a part of the
    /// names of the two players of one duel that both lists have, as when two pages lie half over each other in the app
    /// switcher, or they are the kingdoms' names. A player has one duel in a war, so nothing is lost with such a pair.
    /// Measured with tools/war_names.swift --lone. The letters of a tag that several players carry are no likeness by
    /// themselves: a run that has them has to go three letters on into the name.
    func misread(sharing least: Int = 6) -> [Int] {
        let tagged = Set(battles.flatMap { [$0.attacker, $0.defender] }).reduce(into: [String: Set<String>]()) { tagged, name in
            if let tag = Self.tag(name) { tagged[Self.letters(tag), default: []].insert(Self.letters(name)) }
        }
        func alike(_ reading: [Character], _ name: String) -> Bool {
            let run = Self.run(reading, Array(Self.letters(name)))
            guard let tag = Self.tag(name), tagged[Self.letters(tag)]!.count > 1 else { return run >= least }
            let bare = Self.letters(name.replacing("[\(tag)]", with: ""))
            return run >= max(least, Self.letters(tag).count + 3) || Self.run(reading, Array(bare)) >= least
        }
        let names = battles.map { (one: Array(Self.letters($0.attacker)), other: Array(Self.letters($0.defender))) }
        let mirrored = Set(names.indices.filter { at in names.contains { $0.one == names[at].other && $0.other == names[at].one } })
        let kingdoms = [ours, theirs].compactMap { $0.map { Array(Self.letters($0)) } }
        return names.indices.filter { at in
            // Saved by an earlier version from a line under a name.
            if Self.isLevels(battles[at].attacker, battles[at].defender) { return true }
            guard !mirrored.contains(at) else { return false }
            let (one, other) = names[at]
            return kingdoms.contains(one) && kingdoms.contains(other) || mirrored.contains { duel in
                alike(one, battles[duel].attacker) && alike(other, battles[duel].defender)
            }
        }
    }

    /// Takes in another reading of the same war. `newer` says that it is the later one, whose outcomes then count.
    /// With `whole` this one has every pair of the war: the other then only fills in outcomes, and brings no misread pair.
    mutating func join(_ other: War, newer: Bool, whole: Bool, keeping kept: Set<String> = []) {
        settle()
        for (at, list) in battles.map(list).enumerated() { battles[at].list = list }
        func alike(_ a: Battle, _ b: Battle) -> Bool { a.list == b.list && Self.same(a.attacker, b.attacker) && Self.same(a.defender, b.defender) }
        // What the player removed from the later reading goes; what was removed from the earlier and read again stands.
        if newer { battles.removeAll { pair in (other.removed ?? []).contains { alike($0, pair) } } }
        let lists = other.battles.map(other.list)
        for (at, battle) in other.battles.enumerated() where newer || !(removed ?? []).contains(where: { alike($0, battle) }) {
            var battle = battle
            (battle.list, battle.seen) = (lists[at], other.readings(at))
            guard let mine = battles.firstIndex(where: { $0.list == battle.list && (Self.same($0.attacker, battle.attacker) || Self.same($0.defender, battle.defender)) }) else {
                if !whole { battles.append(battle) }
                continue
            }
            var seen = readings(mine)
            seen.attacker.merge(battle.seen!.attacker, uniquingKeysWith: +)
            seen.defender.merge(battle.seen!.defender, uniquingKeysWith: +)
            battles[mine].seen = seen
            battles[mine].fought = battles[mine].fought || battle.fought
            battles[mine].winner = newer ? battle.winner ?? battles[mine].winner : battles[mine].winner ?? battle.winner
            if !whole { battles[mine].bottom = battles[mine].bottom ?? battle.bottom }
        }
        setRemoved(((removed ?? []) + (other.removed ?? [])).filter { pair in !battles.contains { alike($0, pair) } })
        (ours, theirs) = (ours ?? other.ours, theirs ?? other.theirs)
        outcome = newer ? other.outcome ?? outcome : outcome ?? other.outcome
        classes = classes.map { $0.union(other.classes ?? []) } ?? other.classes
        agree(keeping: kept)
    }

    private func index(of battle: Battle) -> Int? {
        battles.firstIndex { Self.same($0.attacker, battle.attacker) || Self.same($0.defender, battle.defender) }
    }

    /// Whether two readings are of one name: the same letters and digits, give or take a misread letter in
    /// six, or the one cut short of the other.
    static func same(_ a: String, _ b: String, cut: Bool = true) -> Bool { same(Array(letters(a)), Array(letters(b)), cut: cut) }
    private static func same(_ a: [Character], _ b: [Character], cut: Bool = true) -> Bool {
        let longest = max(a.count, b.count)
        if a == b { return true }
        guard min(a.count, b.count) >= 6 else { return false }
        if cut, a.starts(with: b) || b.starts(with: a) { return true }
        var row = Array(0...b.count)
        for (i, letter) in a.enumerated() {
            var last = row[0]
            row[0] = i + 1
            for (j, other) in b.enumerated() {
                let next = min(row[j] + 1, row[j + 1] + 1, last + (letter == other ? 0 : 1))
                last = row[j + 1]
                row[j + 1] = next
            }
        }
        return row[b.count] <= longest / 6
    }

    /// The most letters in a row that both have.
    static func run(_ a: [Character], _ b: [Character]) -> Int {
        var most = 0, row = [Int](repeating: 0, count: b.count + 1)
        for letter in a {
            for at in stride(from: b.count, to: 0, by: -1) {
                row[at] = letter == b[at - 1] ? row[at - 1] + 1 : 0
                most = max(most, row[at])
            }
        }
        return most
    }

    /// Whether two readings are of one kingdom's name, for wars of one day against one own kingdom: as `same`,
    /// with "1" and "l" read as "i" and "0" as "o", and with or without a tag in brackets, which is read as a
    /// stray letter when the name is cut. Measured with tools/war_names.swift --kingdoms.
    static func sameKingdom(_ a: String, _ b: String) -> Bool {
        func forms(_ name: String) -> [String] {
            [name, name.replacing(#/\[[^\]]*\]/#, with: "")].map { String(letters($0).map { "1l".contains($0) ? "i" : $0 == "0" ? "o" : $0 }) }
        }
        return forms(a).contains { a in forms(b).contains { same(a, $0) } }
    }

    /// Which list a pair is in: as stored or by the heading it was read under, or else by a player of it who is in a pair with a list.
    public func list(of battle: Battle) -> List? {
        if let list = battle.list ?? headed(battle) { return list }
        for other in battles {
            guard let list = other.list ?? headed(other) else { continue }
            let own = list == .attack ? other.attacker : other.defender, foe = list == .attack ? other.defender : other.attacker
            if Self.same(own, battle.attacker) || Self.same(foe, battle.defender) { return .attack }
            if Self.same(own, battle.defender) || Self.same(foe, battle.attacker) { return .defence }
        }
        return nil
    }

    /// A pair as the player's kingdom sees it.
    public struct Line: Hashable {
        public var list: List?
        public var own, foe: String
        /// True when the player's kingdom won the battle, false when it lost, nil when nobody has fought it.
        public var won: Bool?
        public var fought: Bool
    }

    /// How one list went for the player's kingdom. A pair that was fought with no winner read is in none of the three.
    public struct Tally: Equatable {
        public var won = 0, lost = 0, idle = 0
        public init(won: Int = 0, lost: Int = 0, idle: Int = 0) { (self.won, self.lost, self.idle) = (won, lost, idle) }
    }

    /// The war as the game counts it, in the counters under the kingdoms' names: a kingdom's score is the attacks
    /// it won, so the other kingdom's is the defenses lost. A pair whose list is not known is not counted.
    public struct Score: Equatable {
        public var attack = Tally(), defence = Tally()
        public var ours: Int { attack.won }
        public var theirs: Int { defence.lost }
    }

    public var score: Score {
        lines.reduce(into: Score()) { score, line in
            guard let list = line.list else { return }
            var tally = list == .attack ? score.attack : score.defence
            if let won = line.won { if won { tally.won += 1 } else { tally.lost += 1 } } else if !line.fought { tally.idle += 1 }
            if list == .attack { score.attack = tally } else { score.defence = tally }
        }
    }

    /// Where the player's kingdom stands: the game's word once the war is decided, the count until then.
    public enum Standing { case victory, defeat, draw, leading, trailing, level }

    public var standing: Standing {
        switch outcome {
        case "VICTORY": return .victory
        case "DEFEAT": return .defeat
        case "DRAW": return .draw
        default:
            let score = score
            return score.ours > score.theirs ? .leading : score.ours < score.theirs ? .trailing : .level
        }
    }

    /// A line for the log when the game's word for the war and the count point apart, which means a row was read
    /// wrongly. Only when both lists hold as many pairs, as a war's do: until then not all of it has been read.
    public var contradiction: String? {
        let lines = lines, score = score
        let attack = lines.filter { $0.list == .attack }.count, defence = lines.filter { $0.list == .defence }.count
        let agrees: Bool
        switch standing {
        case .victory: agrees = score.ours > score.theirs
        case .defeat: agrees = score.ours < score.theirs
        case .draw: agrees = score.ours == score.theirs
        case .leading, .trailing, .level: return nil
        }
        guard !agrees, attack > 0, attack == defence else { return nil }
        return "war count against the game's \(outcome ?? ""): ours \(score.ours), theirs \(score.theirs), pairs \(attack) and \(defence)"
    }

    /// Every pair in the order it was read, with the player's own kingdom first. A pair whose list is not
    /// known is given as it stands on the page, attacker first, and without a result.
    public var lines: [Line] {
        battles.map { battle in
            let list = list(of: battle)
            let attacking = list != .defence
            let won = list == nil ? nil : battle.winner.map { ($0 == .attacker) == attacking }
            return Line(list: list, own: attacking ? battle.attacker : battle.defender, foe: attacking ? battle.defender : battle.attacker, won: won, fought: battle.fought)
        }
    }
}

/// The wars read so far, the newest last.
public struct WarLog: Equatable, Codable {
    public struct Entry: Equatable, Codable, Identifiable {
        public var id = UUID()
        public var war = War()
        /// The day it was first read, and when it was read last.
        public var day: String
        public var read: Date
        /// The moment of that first reading, for the time beside the day. Nil in wars saved before it was kept.
        public var began: Date?
        /// When the war ends by the countdown of the screen that showed one last. Nil in wars saved before this was kept.
        public var ends: Date?
        /// Set once the war has been read whole, so that a pair misread later does not unsay it.
        public var done: Bool?
        /// When both lists were last read to their ends, by the reading that made the war read or by a later look. Nil in wars
        /// saved before this was kept.
        public var whole: Date?
        /// The tab chosen on the last screen that showed the tabs, and when the newest screen since was seen.
        var tab: War.List?
        var tabAt: Date?
        /// Lists of different lengths are never a war read whole, whatever was saved.
        public var isRead: Bool { (done == true || war.isComplete) && war.isEven }
        /// The war is read, and it is over or every duel has its outcome: nothing in it can change.
        public var isClosed: Bool { isRead && (war.outcome != nil || war.battles.allSatisfy { $0.winner != nil }) }

        /// Whether the war has ended, by its countdown, with duels left whose outcome was not read and no word of the game's for it.
        public func lacksResult(at now: Date = Date()) -> Bool {
            war.outcome == nil && !isClosed && ends.map { $0 < now } == true
        }

        /// The game's word for how the war went, once it is decided.
        var verdict: String? {
            switch war.standing {
            case .victory: String(localized: "Victory")
            case .defeat: String(localized: "Defeat")
            case .draw: String(localized: "Draw")
            default: nil
            }
        }

        /// Where the war stands: the game's word once it is decided, and until then who leads as far as it was read.
        public func standing(at now: Date = Date()) -> String {
            let score = war.score
            if let verdict { return verdict + " \(score.ours) – \(score.theirs)" }
            if lacksResult(at: now) { return String(localized: "\(score.ours) – \(score.theirs) when last read. Final result not read.") }
            return switch war.standing {
            case .leading: String(localized: "Leading \(score.ours) – \(score.theirs) when read")
            case .trailing: String(localized: "Trailing \(score.ours) – \(score.theirs) when read")
            default: String(localized: "Level \(score.ours) – \(score.theirs) when read")
            }
        }

        /// The day with its time, as the page, the picture and the tables write it.
        public func when(in zone: TimeZone = .current) -> String {
            guard let began else { return day }
            var time = Date.VerbatimFormatStyle(format: "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)", timeZone: zone, calendar: .init(identifier: .gregorian))
            time.locale = Locale(identifier: "en_US_POSIX")
            return "\(day) \(began.formatted(time))"
        }

        /// The war as a table with the columns of the war tracker that kingdoms keep on the web: one row for
        /// each pair, with the date, the other kingdom and the result of the war repeated on each. After them come the
        /// two kingdoms' scores, also repeated, in columns of the app's own.
        public var csv: String {
            let rows = table { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
            return rows.map { $0.joined(separator: ",") }.joined(separator: "\n") + "\n"
        }

        /// The same table in Markdown, for a note or a chat that draws it.
        public var markdown: String {
            var rows = table { $0.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "|", with: "\\|") }
            rows.insert(rows[0].map { _ in "---" }, at: 1)
            return rows.map { "| " + $0.joined(separator: " | ") + " |" }.joined(separator: "\n") + "\n"
        }

        /// The tables a war is shared as, each with a switch of its own for how it is handed over.
        public enum Table: CaseIterable {
            case csv, markdown

            /// Where the switch is stored.
            public var key: String { self == .csv ? "shareTableAsFile" : "shareMarkdownTableAsFile" }
            /// Until the player chooses: as text the share sheet offers both Copy and Save to Files.
            public var asFileByDefault: Bool { false }
        }

        /// A file, by the ending of its name and what it holds, or text, which the share sheet can copy.
        public enum Handed: Equatable {
            case file(ending: String, content: String)
            case text(String)
        }

        public func handed(_ table: Table, asFile: Bool) -> Handed {
            let (ending, content) = table == .csv ? (".csv", csv) : (".md", markdown)
            return asFile ? .file(ending: ending, content: content) : .text(content)
        }

        /// The column names and a row for each pair. `cell` guards a name against what the format reads in it.
        private func table(_ cell: (String) -> String) -> [[String]] {
            let result = ["VICTORY": "Victory", "DEFEAT": "Defeat", "DRAW": "Draw"][war.outcome ?? ""] ?? (lacksResult() ? "Not read" : "")
            let score = war.score
            var index: [War.List?: Int] = [:]
            let rows = war.lines.map { line in
                index[line.list, default: 0] += 1
                let side = line.list.map { $0 == .attack ? "Attack" : "Defense" } ?? ""
                let status = line.won.map { $0 ? "Win" : "Loss" } ?? (line.fought ? "" : "No Action")
                return [when(), cell(war.theirs ?? ""), result, side, String(index[line.list] ?? 0), cell(line.own), cell(line.foe), status, String(score.ours), String(score.theirs)]
            }
            return ["war_date,opponent,war_result,side,row_index,member_name,opponent_name,status,our_score,opponent_score".components(separatedBy: ",")] + rows
        }
    }

    public internal(set) var wars: [Entry] = []
    /// The player's corrections: a name as it was read, by its letters and digits, and how it is spelt.
    public private(set) var corrections: [String: String] = [:]
    /// The players known of each kingdom, by the kingdom's name, as a war tracker spells them.
    public private(set) var rosters: [String: [String]] = [:]
    public init() {}

    /// The rosters in the page of a war tracker: the kingdom's own members, and for each kingdom it has met
    /// the players it met there. The page holds its data as one JSON object after "DATA = ". Nil when it does not.
    public static func rosters(inTracker page: String) -> [String: [String]]? {
        struct Named: Decodable { var id: Int?; var name: String? }
        struct Battle: Decodable { var opponent, opponent_name: String? }
        struct Tracker: Decodable { var kingdoms: [Named]; var members: [String: [Named]]; var battles: [String: [Battle]]? }
        guard let start = page.range(of: "DATA = ")?.upperBound else { return nil }
        // The object ends where its braces are even again, outside of strings.
        var (depth, quoted, escaped, end) = (0, false, false, start)
        for at in page[start...].indices {
            let sign = page[at]
            if escaped { escaped = false } else if sign == "\\" { escaped = quoted } else if sign == "\"" { quoted.toggle() }
            else if !quoted, sign == "{" { depth += 1 } else if !quoted, sign == "}" { depth -= 1 }
            if depth == 0 { end = page.index(after: at); break }
        }
        guard let tracker = try? JSONDecoder().decode(Tracker.self, from: Data(page[start..<end].utf8)) else { return nil }
        var rosters: [String: Set<String>] = [:]
        for kingdom in tracker.kingdoms {
            guard let name = kingdom.name, let id = kingdom.id else { continue }
            rosters[name, default: []].formUnion((tracker.members[String(id)] ?? []).compactMap(\.name))
        }
        for battle in (tracker.battles ?? [:]).values.joined() {
            guard let kingdom = battle.opponent, !kingdom.isEmpty, let player = battle.opponent_name, !player.isEmpty else { continue }
            rosters[kingdom, default: []].insert(player)
        }
        return rosters.mapValues { $0.sorted() }
    }

    /// Whether the War page says that the names can be fetched: over the pairs of a war, until names have been
    /// fetched or brought by an import, or the player has dismissed it. One page of a tracker names the kingdom and
    /// those it has met, so a player who has fetched once knows the way, whichever kingdoms are still missing.
    public func hintsAtNames(over war: War, dismissed: Bool) -> Bool {
        !dismissed && !war.lines.isEmpty && rosters.values.allSatisfy(\.isEmpty)
    }

    /// Takes in rosters, and writes the wars read so far by them.
    public mutating func learn(_ new: [String: [String]]) {
        rosters.merge(new) { Array(Set($0 + $1)).sorted() }
        // What the player has corrected stands: a roster is from another's hand and may be older.
        for at in wars.indices { wars[at].war.spell(by: rosters, keeping: Set(corrections.values)) }
    }

    private static func key(_ name: String) -> String { War.letters(name) }

    /// A name as the player has corrected it: by the reading that was corrected, or by a reading close to the right spelling.
    public func spelt(_ name: String) -> String {
        corrections[Self.key(name)] ?? corrections.values.sorted().first { War.same($0, name) } ?? name
    }

    /// Takes the player's spelling of a name that was read. It is written into every war, and used for what is read later.
    public mutating func correct(_ read: String, to name: String) {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, name != read else { return }
        // A name corrected a second time: the readings that led to the first spelling lead to the new one.
        for (reading, spelling) in corrections where spelling == read { corrections[reading] = name }
        corrections[Self.key(read)] = name
        for at in wars.indices { wars[at].war.rename(spelt) }
    }

    /// Two screens whose countdowns end this close are of one war, whatever names were read. Within a recording
    /// the end varies by a second and between readings by up to four minutes. The next war begins at least a
    /// quarter of an hour after the last one began, so it ends that much later.
    private static let sameEnd: TimeInterval = 5 * 60
    /// The countdown stands still while the game is in the background, and then shows an end that is too late, by 45
    /// minutes in one recording. So a war of the same name is another one only when its end is this far off.
    private static let otherEnd: TimeInterval = 12 * 3600

    /// Between two wars the game looks for an opponent, for ten minutes to an hour by the players. Of the four wars after
    /// another in the owner's files, each began 58 minutes or more after the last look at the one before. So this
    /// soon after a look at a war, a screen that nothing speaks against is still of it.
    private static let betweenWars: TimeInterval = 5 * 60
    /// Wars against one kingdom further apart than this are two.
    private static let recent: TimeInterval = 3 * 86400

    /// Screens this close follow each other.
    private static let follows: TimeInterval = 20

    /// Whether nothing in the other kingdom's name says that two readings are of different wars.
    private static func mayBe(_ one: War, _ other: War) -> Bool {
        guard let a = one.theirs, let b = other.theirs else { return true }
        return War.sameKingdom(a, b)
    }

    /// Reads one screen into the war it belongs to, and returns how many pairs it read. `taken` is the moment
    /// the screen was shown, when known, which with the countdown gives the end of the war. A screen goes to the
    /// war that has one of its duels, or else to the newest whose end agrees. Otherwise one that names the kingdoms goes there if that is against
    /// the same kingdom and was read within three days, and one that does not if that was read within the hour
    /// (or minutes, see `betweenWars`), unless the ends are far apart or its players meet others there. Any other screen begins a new war. A screen that is not of the page changes nothing.
    /// `note` gets a line for the diagnostics when names changed, with counts and no names.
    @discardableResult public mutating func read(_ rows: [War.Row], at now: Date, day: String, taken: Date? = nil, note: (String) -> Void = { _ in }) -> Int {
        var rows = corrected(rows)
        var probe = War()
        let pairs = probe.read(rows)
        spell(&probe)
        guard pairs > 0 || probe.theirs != nil else { return 0 }
        let ends = taken.flatMap { taken in War.timeLeft(rows).map { taken + $0 } }
        // The duels say it best, whichever war was read last and however long ago: a war that has one of the screen's is its
        // war, and one where two of its players meet others is not. Measured with tools/war_names.swift --duels.
        let duels = wars.map { abs(now.timeIntervalSince($0.read)) < Self.recent ? $0.war.duels(with: probe) : (shared: 0, against: 0) }
        let gaps = wars.map { last in ends.flatMap { ends in last.ends.map { abs(ends.timeIntervalSince($0)) } } }
        // Every war is looked among, the newest first: a screen misread as a war of its own must not hide the real one.
        let fits = wars.indices.last { at in
            duels[at].shared > 0 && gaps[at] ?? 0 < Self.otherEnd && Self.mayBe(probe, wars[at].war)
        } ?? wars.indices.last { at in
            let last = wars[at]
            if let gap = gaps[at], gap <= Self.sameEnd { return true }
            if let gap = gaps[at], gap >= Self.otherEnd { return false }
            if duels[at].against > 1 { return false }
            let age = now.timeIntervalSince(last.read)
            guard let theirs = probe.theirs, let known = last.war.theirs else {
                // A war that has all its duels, or one of these players in another, may be over and the next one begun.
                return age < (last.isRead || duels[at].against > 0 ? Self.betweenWars : 3600)
            }
            // Of one day and against one own kingdom, a name that differs only as misreadings do is that kingdom's:
            // without it "When I" and "WIN 1" made two wars that took turns at being the newest.
            if day == last.day, let ours = probe.ours, let own = last.war.ours, War.same(ours, own), War.sameKingdom(theirs, known) { return true }
            return War.same(theirs, known) && age < Self.recent
        }
        if let fits {
            if fits != wars.count - 1 {
                note("war: a screen joined a war older than the newest")
                wars.append(wars.remove(at: fits))
            }
        } else {
            // A screen caught between two apps can pass for the top of a page: every war's real top has had a countdown,
            // the player's own match or two pairs.
            guard !rows.contains(where: { War.isHeading($0.text) }) || War.timeLeft(rows) != nil || pairs >= 2 || rows.contains(where: { $0.text == "YOUR MATCH" }) else {
                note("war: a screen with too little to begin a war, not taken")
                return 0
            }
            // One pair with no kingdom named, soon after a war it does not fit: misread, or the next war's. The screens beside it tell.
            guard pairs >= 2 || probe.theirs != nil || !wars.contains(where: { now.timeIntervalSince($0.read) < 3600 }) else {
                note("war: a pair that fits no war, too little to begin one, not taken")
                return 0
            }
            wars.append(Entry(day: day, read: now, began: now))
        }
        let at = wars.count - 1, known = wars[at].war.theirs
        let before = wars[at].war.battles, wasRead = wars[at].isRead
        var (brought, left) = (0, 0)
        // The tab seen last goes with the screens that follow each other, until one shows the tabs again.
        if War.showsTabs(rows) {
            wars[at].tab = War.chosenTab(rows)
        } else if let tab = wars[at].tab, let taken, let before = wars[at].tabAt, (0..<Self.follows).contains(taken.timeIntervalSince(before)) {
            rows.append(War.carried(tab))
        } else {
            wars[at].tab = nil
        }
        wars[at].tabAt = taken
        wars[at].war.read(rows, keeping: Set(corrections.values), brought: { brought = $0 }, left: { left = $0 }, note: note)
        if left > 0 { note("war: \(Int(left)) pairs not taken, no line of theirs could be told as the names") }
        spell(&wars[at].war)
        let changed = zip(before, wars[at].war.battles).reduce(0) { $0 + ($1.0.attacker == $1.1.attacker ? 0 : 1) + ($1.0.defender == $1.1.defender ? 0 : 1) }
        if changed > 0 || brought > 0 { note("war names: \(Int(changed)) changed, \(Int(brought)) brought into agreement") }
        // A screen that joined by its end may have the name misread: the first name stands, unless only the new one is in the rosters.
        if let known, let theirs = wars[at].war.theirs, !War.same(theirs, known), War.roster(theirs, in: rosters) == nil || War.roster(known, in: rosters) != nil {
            wars[at].war.theirs = known
        }
        let dropped = wars[at].war.dropMisread()
        if dropped > 0 { note("war: \(Int(dropped)) pairs dropped, misread from two rows or two pages at once") }
        // A winner is never unsaid by a later reading, but the opposite one is taken.
        let turned = dropped > 0 ? 0 : zip(before, wars[at].war.battles).filter { $0.winner != nil && $0.winner != $1.winner }.count
        if turned > 0 { note("war: \(Int(turned)) outcomes read the opposite way, the new one taken") }
        if wars[at].war.isComplete { wars[at].done = true }
        if !wasRead, wars[at].isRead { wars[at].whole = now }
        wars[at].read = now
        wars[at].ends = ends ?? wars[at].ends
        return pairs
    }

    /// The moment a screenshot was taken, from its Exif date, which is in the clock of the phone that took it.
    /// Files a screen as it was seen at `seen`, however much later it is read: that moment is its day, its time left
    /// counts from it, and it is what the screen's war is found by.
    @discardableResult public mutating func read(_ rows: [War.Row], seen: Date, in zone: TimeZone = .current, note: (String) -> Void = { _ in }) -> Int {
        var day = Date.ISO8601FormatStyle(timeZone: zone).year().month().day().dateSeparator(.dash)
        day.timeZone = zone
        return read(rows, at: seen, day: seen.formatted(day), taken: seen, note: note)
    }

    public static func moment(exif: String?, in zone: TimeZone = .current) -> Date? {
        let reader = DateFormatter()
        (reader.locale, reader.timeZone, reader.dateFormat) = (Locale(identifier: "en_US_POSIX"), zone, "yyyy:MM:dd HH:mm:ss")
        return exif.flatMap(reader.date)
    }

    /// Writes a war's names by the rosters and then as corrected: the player may have corrected a roster's spelling.
    private func spell(_ war: inout War) {
        war.spell(by: rosters, keeping: Set(corrections.values))
        if !corrections.isEmpty { war.rename(spelt) }
        war.mendTags(keeping: Set(corrections.values))
    }

    /// Chooses the names of the saved wars anew from their readings, as reading another screen of them would, and says
    /// how many changed: a war read by an earlier version has its names as that one chose them.
    @discardableResult public mutating func respell() -> Int {
        let before = wars.flatMap(\.war.battles)
        for at in wars.indices {
            wars[at].war.agree(keeping: Set(corrections.values))
            spell(&wars[at].war)
        }
        return zip(before, wars.flatMap(\.war.battles)).reduce(0) { $0 + ($1.0.attacker == $1.1.attacker ? 0 : 1) + ($1.0.defender == $1.1.defender ? 0 : 1) }
    }

    private func corrected(_ rows: [War.Row]) -> [War.Row] {
        corrections.isEmpty ? rows : rows.map { ($0.x, $0.y, $0.light, spelt($0.text)) }
    }

    /// The list of the newest war whose end a screen shows, for a screen that has been read into it.
    public func end(of rows: [War.Row]) -> War.List? { wars.last?.war.end(of: corrected(rows)) }

    /// The places in the newest war of the pairs a screen shows, for a screen that has been read into it.
    public func places(on rows: [War.Row]) -> Set<Int> {
        wars.last?.war.places(on: corrected(rows)) ?? []
    }

    public mutating func remove(_ id: UUID) { wars.removeAll { $0.id == id } }

    /// Empties a war to be read again and says how many pairs it had. Who it is between, and when, stays: the next
    /// screens of it go here, and no older war takes its place on the page.
    @discardableResult public mutating func reset(_ id: UUID) -> Int {
        guard let at = wars.firstIndex(where: { $0.id == id }) else { return 0 }
        let old = wars[at].war
        var war = War()
        (war.ours, war.theirs) = (old.ours, old.theirs)
        (wars[at].war, wars[at].done, wars[at].whole, wars[at].tab, wars[at].tabAt) = (war, nil, nil, nil, nil)
        return old.battles.count
    }

    public mutating func removePair(_ line: War.Line, in id: UUID) {
        if let at = wars.firstIndex(where: { $0.id == id }) { wars[at].war.remove(line) }
    }

    public mutating func movePair(_ line: War.Line, to list: War.List, in id: UUID) {
        if let at = wars.firstIndex(where: { $0.id == id }) { wars[at].war.move(line, to: list) }
    }

    /// Makes one of the entries that hold the same war, as earlier versions saved a war begun down its page or
    /// looked at a second time, and says how many went into another. The entry read last stays, with the day of the first.
    @discardableResult public mutating func joinDoubles() -> Int {
        var joined = 0
        for at in wars.indices.reversed() {
            guard let first = wars[..<at].lastIndex(where: { earlier in
                let later = wars[at], (shared, against) = earlier.war.duels(with: later.war)
                if let gap = earlier.ends.flatMap({ ends in later.ends.map { abs(ends.timeIntervalSince($0)) } }), gap >= Self.otherEnd { return false }
                return shared > 1 && shared > against && Self.mayBe(earlier.war, later.war) && abs(later.read.timeIntervalSince(earlier.read)) < Self.recent
            }) else { continue }
            let (earlier, later) = (wars[first], wars[at])
            var one = later
            let kept = Set(corrections.values)
            if earlier.isRead, !later.isRead {
                one.war = earlier.war
                one.war.join(later.war, newer: true, whole: true, keeping: kept)
            } else {
                one.war.join(earlier.war, newer: false, whole: later.isRead, keeping: kept)
            }
            (one.day, one.began) = (min(earlier.day, later.day), earlier.began ?? later.began)
            (one.ends, one.done) = (later.ends ?? earlier.ends, earlier.done == true || later.done == true || one.war.isComplete ? true : nil)
            one.whole = [earlier.whole, later.whole].compactMap { $0 }.max()
            spell(&one.war)
            wars[at] = one
            wars.remove(at: first)
            joined += 1
            // The indices below `first` stand, and those between moved down one: begin again rather than count on them.
            return joined + joinDoubles()
        }
        return joined
    }

    /// Takes in the wars of an exported file that are not here already, and its corrections of names not corrected here,
    /// and writes all wars by them.
    public mutating func merge(_ other: WarLog) {
        wars = (wars + other.wars.filter { new in !wars.contains { $0.id == new.id } }).sorted { $0.read < $1.read }
        corrections.merge(other.corrections) { mine, _ in mine }
        rosters.merge(other.rosters) { Array(Set($0 + $1)).sorted() }
        joinDoubles()
        // The file may bring rosters and corrections that the wars here have not had.
        respell()
    }
}

/// Whether the player is on the war page, so that they are told once for each visit that the reading has begun.
public struct PageVisit {
    private var told = false, misses = 0
    private var left = Date.distantPast, seenThere = Date.distantPast
    public init() {}

    /// A screen of the page calls for the notice. True at the first one of a visit; a kept frame from before the
    /// player left is of the visit that is over.
    public mutating func begins(seen: Date) -> Bool {
        guard seen > left else { return false }
        (misses, seenThere) = (0, max(seenThere, seen))
        defer { told = true }
        return !told
    }

    /// A reading of the page that calls for nothing.
    public mutating func there(seen: Date) {
        if seen > left { (misses, seenThere) = (0, max(seenThere, seen)) }
    }

    /// A reading of something else. Two in a row end the visit: one may be caught in a transition or under a banner.
    /// True when the visit ends with this one.
    @discardableResult public mutating func away(seen: Date) -> Bool {
        guard told, seen > seenThere else { return false }
        misses += 1
        guard misses >= 2 else { return false }
        (told, misses, left) = (false, 0, seen)
        return true
    }
}

/// What the player is told while the war is read in a capture.
public enum WarNotice: Equatable {
    case begun, ended(War.List), read(pairs: Int)
    /// The page is of a war read before, last at that time: told as soon as it is known, once for a look.
    /// What the look then gave: nothing new, or so many duels that stand otherwise than they did,
    /// how many of the war's pairs were seen, and how many duels have no outcome yet. `left` is the list still to
    /// scroll when the look saw all of the other one and not all of the war.
    case already(read: Date, closed: Bool, removed: Int = 0)
    /// `result` is how the war went, when it was over at the look and not at the one before: without the score when not every pair was seen.
    case known(seen: Int, of: Int, open: Int, left: War.List? = nil, result: String? = nil), changed(Int, seen: Int, of: Int, open: Int, left: War.List? = nil, result: String? = nil)
    /// Both lists have been read to their ends, and the named one has fewer pairs: a war has as many in each.
    case short(War.List, attack: Int, defence: Int)
    /// So many pairs are in no list; the named one has fewer pairs, or neither.
    case unplaced(Int, War.List?)
}

extension WarNotice {
    /// What the notice at the end of a look says; nil for the others.
    public var lookDetail: String? {
        func stillNone(_ open: Int) -> String {
            open == 0 ? "" : " " + (open == 1 ? String(localized: "1 duel still has no outcome.") : String(localized: "\(open) duels still have no outcome."))
        }
        /// Every duel is wanted, so a look that saw only part of the war says what is left.
        func part(_ seen: Int, _ of: Int, _ left: War.List?) -> String {
            let soFar = String(localized: "\(seen) of \(of) pairs seen so far.")
            return switch left {
            case .attack: soFar + " " + String(localized: "Scroll Attack as well.")
            case .defence: soFar + " " + String(localized: "Scroll Defense as well.")
            case nil: soFar
            }
        }
        switch self {
        case let .already(read, closed, removed):
            let when = read.formatted(date: Calendar.current.isDateInToday(read) ? .omitted : .abbreviated, time: .shortened)
            return (closed ? String(localized: "This war was last read \(when). There is nothing more to scan.")
                    : String(localized: "This war was last read \(when). Scroll both lists for new outcomes."))
                + (removed == 0 ? "" : " " + String(localized: "Pairs you have removed: \(removed)."))
        case let .known(seen, of, open, left, result?):
            return result + ". " + (seen >= of ? String(localized: "\(seen) pairs seen.") : part(seen, of, left)) + stillNone(open)
        case let .known(seen, of, open, left, nil):
            return (seen >= of ? String(localized: "The war is already read. \(seen) pairs seen, nothing new.") : part(seen, of, left)) + stillNone(open)
        case let .changed(duels, seen, of, open, left, result):
            return (result.map { $0 + ". " } ?? "") + (duels == 1 ? String(localized: "1 duel has a new outcome.") : String(localized: "\(duels) duels have a new outcome."))
                + stillNone(open) + " " + (seen >= of ? String(localized: "\(seen) pairs seen.") : part(seen, of, left))
        default: return nil
        }
    }
}

/// How long what was read to its end can be opened again without notices and signals, as chosen in the settings. 0 is never.
public enum QuietTime {
    public static let key = "quietAfterReading", standard: TimeInterval = 600
    public static let choices: [TimeInterval] = [0, 300, 600, 900, 1800, 3600]
    public static func current(in defaults: UserDefaults = .standard) -> TimeInterval { defaults.object(forKey: key) as? Double ?? standard }

    /// How long ago it was read to its end, when that is less than the quiet time.
    public static func since(_ read: Date?, at now: Date, quiet: TimeInterval = current()) -> Int? {
        read.map { now.timeIntervalSince($0) }.flatMap { (0..<quiet).contains($0) ? Int($0) : nil }
    }
}

/// Says which notice each screen of a capture calls for. A new one begins with nothing told.
public struct WarTeller {
    private var war: UUID?
    private var told: WarNotice?
    /// The lists that had been read to their ends at the screen before.
    private var ended: Set<War.List> = []
    /// What the look under way at a war that is read has seen, and whether the war became read during it.
    /// `told` is how many pairs had been seen when the player was last told of it. `closed` is a war in which
    /// nothing could change when the look began, and `felt` a walk whose end has been taken. `quiet` is a war that had just been read whole when the look began.
    private var look: (war: UUID, seen: Set<Int>, changed: Set<Int>, completed: Bool, told: Int?, closed: Bool, felt: Bool, quiet: Bool)?
    /// The war whose screens of this look left a pair without a list.
    private var loose: UUID?
    public init() {}

    /// `end` is the list whose end the screen shows, after the screen was read into `entry`. What the war has
    /// learnt since the screen before is told too: the list of an end seen earlier, or a pair that was missing.
    /// `before` are the wars as they were before the screen was read, and `seen` the places of the pairs it shows.
    /// A war read before gives one notice at the first screen of a look; `finish` tells what the look gave.
    public mutating func notice(for entry: WarLog.Entry, end: War.List?, before: [WarLog.Entry], seen: Set<Int> = [],
                                now: Date, quiet: TimeInterval, note: (String) -> Void = { _ in }) -> WarNotice? {
        let new = entry.id != war, over = entry.war.ended
        loose = entry.war.unplaced > 0 ? entry.id : nil
        if let old = before.first(where: { $0.id == entry.id }), old.isRead {
            (war, ended, told) = (entry.id, over, nil)
            let said = already(old, now: now, quiet: quiet, note: note)
            look?.seen.formUnion(seen)
            look?.changed.formUnion(entry.war.outcomesChanged(since: old.war))
            return said
        }
        let learnt = new ? nil : over.subtracting(ended).first
        (war, ended) = (entry.id, over)
        let (attack, defence) = entry.war.sizes
        var next = new ? WarNotice.begun : nil
        if over.count == 2, end != nil || learnt != nil || attack == defence {
            next = attack == defence ? .read(pairs: attack) : .short(attack < defence ? .attack : .defence, attack: attack, defence: defence)
        } else if let list = end ?? learnt {
            next = .ended(list)
        }
        guard let next, new || next != told else { return nil }
        told = next
        if case .read = next { look = (entry.id, seen, [], true, nil, false, false, false) }
        return next
    }

    /// That a war is read already, at the first screen of a look at it. `entry` is the war as it was before the screen.
    /// Nil for one that was read whole less than `quiet` seconds ago: it is not asked to be scrolled again (#178).
    public mutating func already(_ entry: WarLog.Entry, now: Date, quiet: TimeInterval, note: (String) -> Void = { _ in }) -> WarNotice? {
        guard look?.war != entry.id else { return nil }
        let since = QuietTime.since(entry.whole, at: now, quiet: quiet)
        look = (entry.id, [], [], false, nil, entry.isClosed, false, since != nil)
        if let since {
            note("no notices or stop signals in this look: both lists of the war were read to their ends \(Int(since)) s ago")
            return nil
        }
        return .already(read: entry.read, closed: entry.isClosed, removed: entry.war.removedCount)
    }

    /// Whether nothing is left to walk through in a war: it was closed when the look began, the look under way read it whole, or that look
    /// has seen every pair of it. A screen with a pair that has no list leaves it to be scrolled again.
    public func walkOver(_ entry: WarLog.Entry) -> Bool {
        guard entry.isRead else { return false }
        guard let look, look.war == entry.id else { return entry.isClosed }
        return look.closed || look.completed || loose != entry.id && look.seen.count >= entry.war.battles.count
    }

    /// Whether the look under way is at a war that had just been read whole when it began.
    public func isQuiet(_ war: UUID) -> Bool { look.map { $0.war == war && $0.quiet } ?? false }

    /// True once for a look at a war read before, when it has seen every pair of it. A war that was closed when
    /// the look began asks for no walk, a look that read the war whole tells that itself, and a quiet one is not felt.
    public mutating func walkEnds(_ entry: WarLog.Entry) -> Bool {
        guard let at = look, at.war == entry.id, !at.completed, !at.closed, !at.felt, !at.quiet,
              loose != entry.id, at.seen.count >= entry.war.battles.count else { return false }
        look?.felt = true
        return true
    }

    /// The war read before that the look under way has seen every pair of, while that is still to be told.
    public func seenWhole(_ saved: @autoclosure () -> WarLog) -> UUID? {
        guard let look, !look.completed, loose == nil, look.told != look.seen.count || !look.changed.isEmpty,
              let entry = saved().wars.first(where: { $0.id == look.war }), look.seen.count >= entry.war.battles.count else { return nil }
        return look.war
    }

    /// What the look gave: a change and the result are always told, and that there is nothing new only when the look is not quiet.
    /// The look that made the war read has told that already. The look ends with this unless it `goesOn`, and then
    /// only what comes after is told later.
    public mutating func finish(_ log: inout WarLog, goesOn: Bool = false, note: (String) -> Void = { _ in }) -> WarNotice? {
        defer { if !goesOn { (look, loose) = (nil, nil) } }
        // A pass of the page, as on the way to the raids, is no look: nothing is told, and nothing is used up.
        if let look, look.seen.isEmpty {
            note("no notice at the end of a look: none of the war's pairs was seen")
            return nil
        }
        // One notice for a look: a new outcome comes first, then pairs without a list, which stay and are asked for
        // after the next look, and then what the look saw of a war read before.
        // Nothing can change in a war that is read and whose result the page gives, so nothing more is asked of it.
        if look?.changed.isEmpty != false, let loose, let entry = log.wars.first(where: { $0.id == loose }), entry.war.unplaced > 0 {
            if !entry.isClosed, look?.quiet != true {
                self.loose = nil
                let lists = entry.war.lines.map(\.list)
                let attack = lists.count { $0 == .attack }, defence = lists.count { $0 == .defence }
                return .unplaced(entry.war.unplaced, attack < defence ? .attack : defence < attack ? .defence : nil)
            }
            note("no notice of pairs without a list: \(entry.isClosed ? "the war is read and the page gives its result" : "the war had just been read whole when the look began")")
        }
        guard let look, let at = log.wars.firstIndex(where: { $0.id == look.war }) else { return nil }
        let battles = log.wars[at].war.battles
        let war = log.wars[at].war
        // A duel not fought when the war is over stays without an outcome.
        let seen = look.seen.count, of = battles.count, open = battles.filter { $0.winner == nil && (war.outcome == nil || $0.fought) }.count
        let whole = [War.List.attack, .defence].filter { list in battles.indices.allSatisfy { war.list(of: battles[$0]) != list || look.seen.contains($0) } }
        // What counts is what the player was told when the look began: a war that was going on then may be over now.
        let ended = war.outcome != nil && !look.closed
        let result = ended ? seen >= of ? log.wars[at].standing() : log.wars[at].verdict : nil
        let left: War.List? = !look.closed && seen < of && whole.count == 1 ? (whole[0] == .attack ? .defence : .attack) : nil
        // In the look that read the war whole, an outcome that comes later belongs to that reading and is no news.
        self.look?.told = seen
        self.look?.changed = []
        // The first time the look has seen every pair: what it reads after that is no new reading of the whole war.
        if !look.completed, seen >= of, look.told != seen { log.wars[at].whole = log.wars[at].read }
        if !look.completed, !look.changed.isEmpty { return .changed(look.changed.count, seen: seen, of: of, open: open, left: left, result: result) }
        if look.completed || look.told == seen { return nil }
        if look.closed {
            note("no notice at the end of a look: nothing in the war can change, which was told when it began")
            return nil
        }
        if look.quiet, !ended {
            note("no notice at the end of a look: nothing is new in the war, which had just been read whole when the look began")
            return nil
        }
        return .known(seen: seen, of: of, open: open, left: left, result: result)
    }
}
