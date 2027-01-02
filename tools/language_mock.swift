// Draws Orna's item page in the languages there is no picture of, to try the app's reading of their letters on:
//
//   tools/fetch_codex_languages.py local/codex-languages
//   swift tools/language_mock.swift local/codex-languages/words.json local/codex-languages/mocks
//   local/measure_language local/codex-languages/mocks       (built as the head of tools/measure_language.swift says)
//
// For each language and item in words.json, CODE-N.png is the page with the codex's words at the places the game has
// them, at the size of an iPhone 16 Pro's screen, and CODE-N-heading.png the same with the heading under the stats in
// that language too, which has been in English wherever it was seen. The codex has longer labels than the game ("Verteidigung" for "Ver"),
// and not the words "Inventory", "STATS" and "DETAILS": its words for "Items", "Attack" and "Items" again stand there.
// The fonts are the system's. So it says whether the letters are read, and not how the page looks.

import AppKit

if let flag = CommandLine.arguments.dropFirst().first(where: { $0.hasPrefix("-") }) {
    let help = !Set(CommandLine.arguments).isDisjoint(with: ["-h", "--help"])
    print("usage: swift tools/language_mock.swift WORDS.json FOLDER")
    if !help { print("unknown argument \(flag)") }
    exit(help ? 0 : 2)
}
guard CommandLine.arguments.count == 3 else { print("usage: swift tools/language_mock.swift WORDS.json FOLDER"); exit(2) }

struct Page: Decodable {
    struct Item: Decodable { var name, text, tier: String; var stats: [[String]] }
    var title: String
    var items: [Item]
}

let (width, height) = (1206, 2622)
let out = URL(fileURLWithPath: CommandLine.arguments[2])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let pages = try JSONDecoder().decode([String: Page].self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))

/// The text with its left edge or its middle at `x`, its middle at `y` from the top, in shares of the screen.
func draw(_ text: String, left: CGFloat? = nil, middle: CGFloat = 0.5, _ y: CGFloat, size: CGFloat = 42, _ color: NSColor = .white) {
    let line = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size), .foregroundColor: color])
    let x = left.map { $0 * CGFloat(width) } ?? middle * CGFloat(width) - line.size().width / 2
    line.draw(at: NSPoint(x: x, y: (1 - y) * CGFloat(height) - line.size().height / 2))
}

// Not English, whose page has words of its own that are not the codex's.
for (code, page) in pages.sorted(by: { $0.key < $1.key }) where code != "en" {
    for (index, item) in page.items.enumerated() {
        for heading in ["", "-heading"] {
            let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
                                          hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            NSColor.black.setFill()
            NSRect(x: 0, y: 0, width: width, height: height).fill()
            draw("10:33", left: 0.08, 0.038)
            draw(item.name, left: 0.031, 0.094, size: 40, .lightGray)
            draw(page.title, left: 0.031, 0.115, size: 50)
            draw(item.name, 0.261, size: 48)
            draw("★ \(item.tier)", 0.3)
            draw(String(item.text.prefix(50)), 0.34, size: 40, .lightGray)
            draw(item.stats[0][0].uppercased(), left: 0.066, 0.4)
            // The last row of the codex's is the number of slots, which the game has under its details.
            var (rows, row) = ([String](), "")
            for stat in item.stats.dropLast() {
                let one = "\(stat[0]): \(stat[1]) (+12)"
                if !row.isEmpty, NSAttributedString(string: row + "  " + one, attributes: [.font: NSFont.systemFont(ofSize: 38)]).size().width > 1060 {
                    rows.append(row)
                    row = ""
                }
                row += (row.isEmpty ? "" : "  ") + one
            }
            rows.append(row)
            for (number, row) in rows.enumerated() { draw(row, 0.427 + 0.026 * CGFloat(number), size: 38) }
            let foot = 0.427 + 0.026 * CGFloat(rows.count - 1)
            draw(heading.isEmpty ? "DETAILS" : page.title.uppercased(), left: 0.066, foot + 0.05)
            draw("2027-01-02", left: 0.508, foot + 0.11)
            NSGraphicsContext.current?.flushGraphics()
            try bitmap.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("\(code)-\(index + 1)\(heading).png"))
        }
    }
}
print("\(pages.count { $0.key != "en" }) languages drawn in \(out.path)")
