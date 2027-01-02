// Knows Orna's item page when the game is set to another language than English, which the app cannot read.

import CoreGraphics
import Foundation

/// The page is known by its form and by the absence of the English words: which words stand there instead differs between
/// 18 languages, some labels are the same as in English, and Korean letters are not read as letters at all. The form is
/// rows of "label: number (+number)" with the heading of the next box at the left edge right under them.
/// The item's name says nothing: an item keeps the one it had in the language it was picked up in.
/// Measured with tools/measure_language.swift.
public enum OtherLanguage {
    public static var title: String { String(localized: "Orna is not in English") }
    public static var detail: String {
        String(localized: "Goggles can only read the game in English. Change Language in Orna, under Options, Gameplay. Items with a quality keep their names.")
    }

    /// Words of a page in English, each in view where the stats stand below the top: one of them is enough to know it by.
    private static let english = ["Inventory", "STATS", "ADORNMENTS", "ANGUISHED", "Equip place", "Acquired", "Useable by"]

    /// "Ver: 144 (+124)", "障壁： 2% (+1)": the label's last word, and the difference to the item worn.
    /// A lone 0 is read as "o".
    nonisolated(unsafe) private static let stat = #/([^\s:：()]+) ?[:：] ?(?:-? ?\d[\d\h,.'’]*|[oO])%? ?\([+-] ?[\doO]/#

    public static func isItem(_ found: [(box: CGRect, text: String)]) -> Bool {
        // Boxes count from the foot of the screen.
        let lines = found.map { (left: $0.box.minX, right: $0.box.maxX, y: 1 - $0.box.midY, text: $0.text) }
        guard !lines.contains(where: { line in english.contains { line.text.hasPrefix($0) || ItemScreen.oneApart(line.text, $0) } }) else { return false }
        let rows = lines.map { line in (y: line.y, labels: line.text.matches(of: stat).map { String($0.1) }) }.filter { !$0.labels.isEmpty }
        let labels = rows.flatMap(\.labels), foreign = labels.filter { ItemScreen.statKeys[$0] == nil }
        guard let top = rows.map(\.y).min(), let foot = rows.map(\.y).max(), top > 0.2, foot - top < 0.15, labels.count >= 2 else { return false }
        func heading(_ range: ClosedRange<CGFloat>) -> Bool {
            lines.contains { 0.045...0.09 ~= $0.left && $0.right < 0.4 && range ~= $0.y && !$0.text.contains(where: \.isNumber) }
        }
        // Where every label is as in English, the stats' own heading has been read and is not.
        return heading(foot + 0.03...foot + 0.2) && (foreign.count * 2 >= labels.count || heading(top - 0.05...top - 0.01))
    }
}

/// Says once in a capture that the game is not in English.
public struct OtherLanguageTeller {
    /// The page is seen once, and a second look at it is wanted: a still page sends no frame of its own accord.
    public private(set) var doubtful = false
    private var told = false, english = Date.distantPast
    /// A page in English read so many seconds ago says that the game is in English.
    private static let recent: TimeInterval = 20
    public init() {}

    /// A reading of the screen shown at `seen`: of an item's page in another language, or in English. True when it is to be told.
    public mutating func tells(other: Bool, english item: Bool, seen: Date) -> Bool {
        if item { english = max(english, seen) }
        guard other, !told, seen.timeIntervalSince(english) > Self.recent else {
            doubtful = false
            return false
        }
        told = doubtful
        doubtful.toggle()
        return told
    }
}
