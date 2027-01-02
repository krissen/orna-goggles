// The bundled item catalog and the step from a parsed screen to a finished scan.

import Foundation

public struct CatalogItem: Decodable, Equatable {
    public let id: String
    public let name: String
    public let stats: [String: Int]
    /// 1 boss scaling, -1 normal scaling, 0 unknown.
    public let boss: Int
    /// Celestial weapons scale normally, go to level 20 and get no forge bonus.
    public let celestial: Bool
    /// Where the item goes, in the source's words ("weapon", "off_hand", "accessory", …). Nil when the catalog does not say.
    public let place: String?

    public init(id: String, name: String, stats: [String: Int], boss: Int, celestial: Bool = false, place: String? = nil) {
        (self.id, self.name, self.stats, self.boss, self.celestial, self.place) = (id, name, stats, boss, celestial, place)
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            id: values.decode(String.self, forKey: .id), name: values.decode(String.self, forKey: .name),
            stats: values.decode([String: Int].self, forKey: .stats), boss: values.decode(Int.self, forKey: .boss),
            celestial: values.decodeIfPresent(Bool.self, forKey: .celestial) ?? false,
            place: values.decodeIfPresent(String.self, forKey: .place))
    }

    private enum CodingKeys: String, CodingKey { case id, name, stats, boss, celestial, place }
}

public struct Catalog {
    public let items: [CatalogItem]
    /// The raids' names as YACO spells them.
    public let raids: [String]
    /// The events' names as YACO spells them. Not every event is there: "Frostfallen" is not.
    public let events: [String]
    private let byName: [String: [CatalogItem]]
    /// Every letter that stands in an item's English name.
    private let letters: Set<Character>

    public init(items: [CatalogItem], raids: [String] = [], events: [String] = []) {
        (self.items, self.raids, self.events) = (items, raids, events)
        byName = Dictionary(grouping: items) { Self.key($0.name) }
        letters = Set(byName.keys.joined().filter(\.isLetter))
    }

    /// Names are looked up without regard to case or to which apostrophe is used.
    private static func key(_ name: some StringProtocol) -> String { name.lowercased().replacingOccurrences(of: "’", with: "'") }

    /// The catalog built by tools/import_yaco.py.
    public static let bundled: Catalog = {
        struct File: Decodable { let items: [CatalogItem]; let raids, events: [String]? }
        guard let url = Bundle.module.url(forResource: "items", withExtension: "json"),
              let file = try? JSONDecoder().decode(File.self, from: Data(contentsOf: url))
        else { return Catalog(items: []) }
        return Catalog(items: file.items, raids: file.raids ?? [], events: file.events ?? [])
    }()

    /// Whether the name has a letter that no English name has: an item with a quality keeps the name it had in the language
    /// the game stood in when it was found.
    public func isForeign(_ name: String) -> Bool { !letters.isEmpty && Self.key(name).contains { $0.isLetter && !letters.contains($0) } }

    /// Items whose name is `name` without the element words in front of it. "Angelic Arisen Qatvanga" finds
    /// "Arisen Qatvanga": element prefixes are not in the catalog, Arisen variants are.
    /// A few names occur twice in the catalog, so the result can hold more than one item.
    public func matches(name: String) -> [CatalogItem] {
        let words = Self.key(name).split(separator: " ")
        for start in words.indices {
            if let found = byName[words[start...].joined(separator: " ")] { return found }
            // Only an element word may be dropped. Without this, a misread "Arisen" gave the plain item's values.
            guard Elements.words.contains(String(words[start])) else { break }
        }
        return []
    }

    /// The items a name that is not listed may stand for: without its first word that is no element word, which
    /// is then a word the game put in front, or that of another item. The stats have to tell which (`Scan.unlisted`).
    public func base(of name: String) -> (word: String, items: [CatalogItem])? {
        let words = name.split(separator: " ")
        guard matches(name: name).isEmpty, let at = words.firstIndex(where: { !Elements.words.contains(Self.key($0)) }) else { return nil }
        let items = matches(name: words.dropFirst(at + 1).joined(separator: " "))
        return items.isEmpty ? nil : (String(words[at]), items)
    }
}

public struct Scan: Equatable {
    public let item: CatalogItem
    public let screen: ItemScreen
    public let result: Assessment.Result
    /// Whether the stats give the same quality as the game's rating. Nil without a rating, and when the stats
    /// alone give no single quality (no stats, or adornments not yet read).
    public let ratingAgrees: Bool?
    /// The adornments on the item. Nil until its slot count is read.
    public private(set) var wearing: Adornments.Wearing?
    /// The word left out of a name that is not listed, to take the item for the one its stats fit. Nil otherwise.
    public private(set) var dropped: String?

    /// What keeps a listed item from standing for a name that is not listed: "a" the page shows other stats than
    /// it has, "b" no quality fits them all, "c" the quality is not one the quality word allows, "d" it has too
    /// few stats for a match to show anything. Nil when it may.
    private static func failure(_ screen: ItemScreen, taking sum: [String: Int], as item: CatalogItem, bossScaling: Bool) -> Character? {
        guard item.stats.count >= 2 else { return "d" }
        let stats = screen.stats(without: sum).filter { $0.value != 0 }
        guard Set(stats.keys) == Set(item.stats.keys) else { return "a" }
        // Crit and dexterity take no quality, and have to read as they do on every such item.
        let unscaled = stats.allSatisfy { key, value in
            !Assessment.skippedStats.contains(key)
                || value == Assessment.value(of: key, base: item.stats[key]!, level: screen.level, quality: 100, bossScaling: bossScaling, celestial: item.celestial)
        }
        guard unscaled, screen.levelCertain, screen.level <= (item.celestial ? 20 : 13),
              let result = Assessment.quality(stats: stats, baseStats: item.stats, level: screen.level, bossScaling: bossScaling, celestial: item.celestial),
              result.exact else { return "b" }
        return result.range.overlaps(screen.qualityClass) ? nil : "c"
    }

    private static func scalings(_ item: CatalogItem) -> [Bool] { item.celestial ? [false] : item.boss == 0 ? [false, true] : [item.boss > 0] }

    /// For a name that is not listed and has a listed item under it: the word left out, that item, and what keeps
    /// it from being taken, the furthest that any way of reading it got. Nil for every other name.
    public static func unlisted(screen: ItemScreen, adornments: Adornments = .init(), catalog: Catalog = .bundled)
        -> (word: String, base: CatalogItem, failed: Character?)? {
        guard !screen.random, let base = catalog.base(of: screen.name) else { return nil }
        let sums = adornments.isEmpty ? [[:]] : [[:]] + adornments.totals()
        var best: (CatalogItem, Character)?
        for item in base.items {
            for bossScaling in scalings(item) {
                for sum in sums {
                    guard let failed = failure(screen, taking: sum, as: item, bossScaling: bossScaling) else { return (base.word, item, nil) }
                    let order: [Character] = ["d", "a", "b", "c"]
                    if best.map({ order.firstIndex(of: failed)! > order.firstIndex(of: $0.1)! }) ?? true { best = (item, failed) }
                }
            }
        }
        return best.map { (base.word, $0.0, $0.1) }
    }

    /// The name under the standard template, for example "188% Dokkalfar Sword".
    public var generatedName: String { NameTemplate.render(NameTemplate.standard, scan: self) }

    /// A fixed scan for previews of the name template.
    public static let sample = Scan(
        lines: ["Ornate Angelic Arisen Qatvanga", "Inventory", "Ornate Angelic Arisen Qatvanga", "Level 10", "STATS",
                "Mag: 1 245 (+560) Mana: 608 (+120)", "Ward: 107% (+40)", "DETAILS"],
        catalog: Catalog(items: [CatalogItem(
            id: "arisen-qatvanga", name: "Arisen Qatvanga", stats: ["magic": 325, "mana": 160, "ward": 26], boss: -1)]))!

    /// Nil when the lines are not an item screen (see `ItemScreen`) or the item is unknown. An item that no quality
    /// explains (adorned, misread) comes back with `result.exact == false`.
    public init?(lines: [String], catalog: Catalog = .bundled) {
        guard let screen = ItemScreen(lines: lines) else { return nil }
        self.init(screen: screen, catalog: catalog)
    }

    /// `adornments` are the rows collected further down the same item's screen. The scan is exact when
    /// every way to fill the item's slots with them that leaves stats a quality explains gives the same quality.
    public init?(screen: ItemScreen, adornments: Adornments = .init(), catalog: Catalog = .bundled) {
        // What the adornments add is taken off the stats. The stats as shown are kept as a reading
        // that cannot be exact, so that an adorned item still comes back, with "?" for its quality.
        let sums = adornments.isEmpty ? [[:]] : [[:]] + adornments.totals()
        // A name can match more than one item, and an item's scaling can be unknown. Assess every
        // reading: the scan is exact only when all readings that fit the screen give the same quality.
        var exact: [(CatalogItem, Assessment.Result)] = []
        var fallback: (CatalogItem, Assessment.Result)?
        var worn: [String: Int]?
        let base = screen.random ? nil : catalog.base(of: screen.name)
        for item in screen.random ? [] : base?.items ?? catalog.matches(name: screen.name) {
            for bossScaling in Self.scalings(item) {
              for sum in sums {
                if base != nil, Self.failure(screen, taking: sum, as: item, bossScaling: bossScaling) != nil { continue }
                guard var result = Assessment.quality(
                    stats: screen.stats(without: sum), baseStats: item.stats, level: screen.level,
                    bossScaling: bossScaling, celestial: item.celestial)
                else { continue }
                if sum.isEmpty && (!adornments.isEmpty || adornments.unread) { result = .init(quality: result.quality, range: result.range, exact: false) }
                // The quality must also lie in the class the game shows: "Famed" cannot be 180 %.
                if result.exact {
                    let shown = screen.qualityClass
                    let low = max(result.range.lowerBound, shown.lowerBound)
                    let high = min(result.range.upperBound, shown.upperBound)
                    result = low > high
                        ? .init(quality: result.quality, range: result.range, exact: false)
                        : .init(quality: min(max(result.quality, low), high), range: low...high, exact: true)
                }
                // A quality computed at the wrong level is wrong, however well it fits.
                // That includes a level the item cannot have: 13 is the top, 20 for a celestial weapon.
                if !screen.levelCertain || screen.level > (item.celestial ? 20 : 13) { result = .init(quality: result.quality, range: result.range, exact: false) }
                if result.exact, !sum.isEmpty { worn = worn ?? sum }
                if result.exact { exact.append((item, result)) } else { fallback = fallback ?? (item, result) }
              }
            }
        }
        var found = exact.first ?? fallback
        var fromStats = found?.1
        if let first = found?.1, exact.contains(where: { $0.1 != first }) {
            let low = exact.map(\.1.range.lowerBound).min()!, high = exact.map(\.1.range.upperBound).max()!
            fromStats = .init(quality: first.quality, range: low...high, exact: false)
        }
        // A name that is not listed is taken for another only when the stats say so, with no doubt left.
        if base != nil, fromStats?.exact != true { (found, fromStats) = (nil, nil) }
        let word = found == nil ? nil : base?.word
        // The game's rating is (quality + forge bonus) / 2, so it gives the quality outright, also for an item
        // the catalog does not have.
        let known = found?.0 ?? catalog.matches(name: screen.name).first
        // Above level 13 only celestial weapons remain, which get no forge bonus, in the catalog or not.
        let quality = screen.rating.map { Int(($0 * 2).rounded()) - Assessment.forgeBonus(level: screen.level, celestial: known?.celestial ?? (screen.level > 13)) }
        // A rating that gives a quality outside the class the game shows is a misread, and the stats decide.
        if let quality, screen.levelCertain, screen.qualityClass.contains(quality) {
            let item = known ?? CatalogItem(id: "", name: screen.name, stats: [:], boss: 0)
            self.init(item: item, screen: screen, result: .init(quality: quality, range: quality...quality, exact: true),
                      ratingAgrees: fromStats.flatMap { $0.exact ? $0.range.contains(quality) : nil })
            (wearing, dropped) = (adornments.wearing(sum: worn), word)
            return
        }
        guard let item = found?.0, let fromStats else { return nil }
        self.init(item: item, screen: screen, result: fromStats)
        (wearing, dropped) = (adornments.wearing(sum: worn), word)
    }

    init(item: CatalogItem, screen: ItemScreen, result: Assessment.Result, ratingAgrees: Bool? = nil) {
        self.item = item
        self.screen = screen
        self.result = result
        self.ratingAgrees = ratingAgrees
    }
}
