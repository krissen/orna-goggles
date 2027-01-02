// Lays each kind of the app's own notices over the game's screens and reads them as the app does: every kind of notice
// against every kind of screen, on real pictures. Counts, for each cell, the pictures where the notice was found, and
// what each reader then said that it does not say of the bare picture: "wrong" is a name, value, pair or raid that the
// bare picture does not have, "unread" one that is only missing. The first of the two figures is with everything read,
// the second with what lies under the notice left out (Sources/GogglesCore/OwnNotices.swift).
//
//   swiftc -O -parse-as-library -o local/notice_matrix tools/notice_matrix.swift Sources/GogglesCore/*.swift
//   local/notice_matrix [--each N] [--say] [--real] [--draw FOLDER] Sources/GogglesCore/Resources/items.json PICTURE...
//
// The pictures are sorted into kinds by what the readers make of them bare, and N of each kind are used (12). The notice
// is drawn: the shape, the places and the letters are measured on the phone's pictures of 2026-12-30, the screen under it
// is the game's own. --say names what was wrong; the output then holds other players' names.
// With --draw FOLDER each notice is drawn over the first picture, and saved as KIND.png in the folder, and nothing is read.
// With --real the pictures are read as they are, each with the notices as sent, and the ones where one was found are listed.

import AppKit
import SwiftUI
import Vision

extension Bundle { static let module = Bundle(url: URL(fileURLWithPath: CommandLine.arguments.first { $0.hasSuffix("items.json") } ?? "items.json").deletingLastPathComponent())! }

typealias Line = (left: Double, right: Double, y: Double, text: String)

let notices: [(kind: String, title: String, body: String)] = [
    ("item", "190% Asgard Helmet", "Ornate Shocking Asgard Helmet, level 1."),
    ("item, more lines", "97% Balor Helmet", "Ornate Balor Helmet, level 11.\nDef: 814 (-572) Res: 162 (-561)\nWishlist: Tank, Mage"),
    ("item not assessed", "Enchanted Heimdall's Shield", "A randomly generated item cannot be assessed."),
    ("stop", "Picture taken", "Scroll on."), ("stops read", "All stops are read", "The scanning has caught up."),
    ("stops missed", "Some stops were missed", "Scroll through the lists again: 3 stops were not read."),
    ("record stops missed", "Some stops were missed", "Scroll through the record again: 3 stops were not read."),
    ("item stops missed", "Some stops were missed", "Scroll through the adornments again: 3 stops were not read."),
    ("war begun", "Scanning the kingdom war", "Scroll on to the end of both Attack and Defense."),
    ("war list read", "Attack is read", "Go on with Defense."), ("war read", "Kingdom war read", "13 pairs in each list."),
    ("war known", "Kingdom war read", "This war was last read 30 dec. 2026 7:53. There is nothing more to scan. Pairs you have removed: 1."),
    ("war part", "Kingdom war seen in part", "12 of 26 pairs seen, nothing new. Defense was not read to its end."),
    ("war updated", "Kingdom war updated", "2 duels have a new outcome. 3 duels still have no outcome."),
    ("war again", "Scroll both lists again", "Pairs without a list: 2. Scroll more slowly, so that the screens overlap."),
    ("ranks", "Rank saved", "Global #1203 · Regional #44 · Competitive #310. Keep scrolling to add the rest of the record."),
    ("record", "Player record saved", "212 values read today."),
    ("raid", "Raid started: Fallen Titan", "2 000 000 orns. 6 000 000 today."),
    ("language", "Orna is not in English", "Goggles can only read the game in English. Change Language in Orna, under Options, Gameplay. Items with a quality keep their names."),
    ("language sv", "Orna är inte på engelska", "Goggles kan bara läsa spelet på engelska. Byt Language i Orna, under Options, Gameplay. Föremål med kvalitet behåller sina namn."),
    ("name", "Name not in English", "Goggles only knows the English names. An item with a quality keeps the name it had when you found it."),
    ("name sv", "Namnet är inte på engelska", "Goggles känner bara till de engelska namnen. Ett föremål med kvalitet behåller det namn det hade när du hittade det."),
]

/// The notice as iOS draws it, in the pixels of a phone 1206 wide.
struct Drawn: View {
    let title, text: String
    var body: some View {
        HStack(spacing: 38) {
            RoundedRectangle(cornerRadius: 26).fill(Color(red: 0.9, green: 0.88, blue: 0.78)).frame(width: 114, height: 114)
            VStack(alignment: .leading, spacing: 13) {
                HStack { Text(title).font(.system(size: 46, weight: .semibold)).lineLimit(1); Spacer(); Text("nu").font(.system(size: 40)).opacity(0.7) }
                Text(text).font(.system(size: 46)).lineSpacing(13).lineLimit(4).frame(width: 760, alignment: .leading)
            }
        }
        .foregroundStyle(.white).padding(.leading, 42).padding(.trailing, 50).padding(.vertical, 40)
        .frame(width: 1154, alignment: .leading)
        .background(Color(white: 0.28).opacity(0.86), in: RoundedRectangle(cornerRadius: 72))
    }
}

@main struct NoticeMatrix {
    static func read(_ image: CGImage) -> [Line] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        do { try VNImageRequestHandler(cgImage: image).perform([request]) } catch { print("text not read: \(error)"); exit(1) }
        return (request.results ?? []).compactMap { result in
            result.topCandidates(1).first.map { (result.boundingBox.minX, result.boundingBox.maxX, 1 - result.boundingBox.midY, $0.string) }
        }
    }

    /// The picture with a notice on it, and where the notice ends.
    @MainActor static func covered(_ picture: CGImage, title: String, text: String) -> (CGImage, Double) {
        let renderer = ImageRenderer(content: Drawn(title: title, text: text))
        let banner = renderer.cgImage!
        let scale = Double(picture.width) / 1206, height = Double(picture.height), top = 0.0675 * 2622 * scale
        let context = CGContext(data: nil, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(picture, in: CGRect(x: 0, y: 0, width: Double(picture.width), height: height))
        let size = (width: Double(banner.width) * scale, height: Double(banner.height) * scale)
        context.draw(banner, in: CGRect(x: (Double(picture.width) - size.width) / 2, y: height - top - size.height, width: size.width, height: size.height))
        return (context.makeImage()!, (top + size.height) / height)
    }

    static func war(_ lines: [Line], under: Double?) -> [String] {
        guard lines.contains(where: { War.isHeading($0.text) }) || lines.filter({ $0.text == "VS" }).count > 1, !War.isGauntlet(lines.map(\.text)) else { return [] }
        var rows: [War.Row] = lines.map { (x: ($0.left + $0.right) / 2, y: $0.y, light: 0.5, text: $0.text) }
        if let under { rows = War.uncovered(rows, below: under) }
        return War().pairs(on: rows).flatMap { ["\($0.attacker) - \($0.defender)"] }
    }

    /// What every reader says of a screen, a line each. `under` is where a notice that was left out ended.
    static func said(_ lines: [Line], under: Double?) -> [String: [String]] {
        let texts = lines.map(\.text)
        var said: [String: [String]] = [:]
        if let item = ItemScreen(lines: texts, underNotice: under != nil) {
            said["item"] = [item.displayName] + item.stats.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }
        }
        said["war"] = war(lines, under: under)
        let record = PlayerScreen(rows: lines.map { ($0.left, $0.right, $0.y, $0.text) })
        if record.headed || record.stats.count > 3 { said["record"] = record.stats.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" } + record.sections.sorted() }
        var raid = RaidReader()
        said["raid"] = raid.read(texts, at: Date()).map { "\($0)" }
        return said.filter { !$0.value.isEmpty }
    }

    @MainActor static func main() {
        setvbuf(stdout, nil, _IOLBF, 0)
        var arguments = Array(CommandLine.arguments.dropFirst()), each = 12
        if let at = arguments.firstIndex(of: "--each"), at + 1 < arguments.count, let number = Int(arguments[at + 1]) { each = number; arguments.removeSubrange(at...(at + 1)) }
        var folder: URL?
        if let at = arguments.firstIndex(of: "--draw"), at + 1 < arguments.count { folder = URL(fileURLWithPath: arguments[at + 1]); arguments.removeSubrange(at...(at + 1)) }
        let say = arguments.contains("--say"), real = arguments.contains("--real")
        arguments.removeAll { ["--say", "--real"].contains($0) }
        guard arguments.count > 1, arguments[0].hasSuffix("items.json"), !arguments.contains(where: { $0.hasPrefix("-") }) else {
            print("usage: notice_matrix [--each N] [--say] [--real] [--draw FOLDER] ITEMS.json PICTURE...")
            exit(CommandLine.arguments.contains { ["-h", "--help"].contains($0) } ? 0 : 2)
        }
        if let folder {
            guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: arguments[1]) as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { print("not a picture: \(arguments[1])"); exit(1) }
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                for notice in notices {
                    try NSBitmapImageRep(cgImage: covered(image, title: notice.title, text: notice.body).0).representation(using: .png, properties: [:])!
                        .write(to: folder.appendingPathComponent(notice.kind + ".png"))
                }
            } catch { print("not drawn: \(error.localizedDescription)"); exit(1) }
            print("\(notices.count) notices drawn")
            return
        }
        var sent = OwnNotices()
        for notice in notices { sent.add(title: notice.title, body: notice.body) }
        func reach(_ lines: [Line]) -> Double? { sent.reach(lines.map { ($0.y, $0.text) }) }
        var kinds: [String: [(name: String, image: CGImage, lines: [Line])]] = [:]
        var found = 0
        for path in arguments.dropFirst() {
            guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { print("not a picture: \(path)"); continue }
            let lines = read(image)
            if let end = reach(lines) {
                found += 1
                if real { print("\(path): a notice down to \(end.formatted(.number.precision(.fractionLength(3)))): \(lines.filter { $0.y < end }.map(\.text).joined(separator: " | "))") }
                continue
            }
            let said = said(lines, under: nil)
            let kind = ["raid", "war", "record", "item"].first { said[$0] != nil } ?? "other"
            kinds[kind, default: []].append((path, image, lines))
        }
        print("\(arguments.count - 1) pictures, \(found) with one of these notices on them already, left out; bare: \(kinds.map { "\($0.value.count) \($0.key)" }.sorted().joined(separator: ", "))")
        if real { return }
        for (kind, all) in kinds.sorted(by: { $0.key < $1.key }) {
            let step = max(Double(all.count) / Double(each), 1)
            let pictures = stride(from: 0.0, to: Double(all.count), by: step).prefix(each).map { all[Int($0)] }
            print("\n\(kind), \(pictures.count) pictures".padding(toLength: 26, withPad: " ", startingAt: 0) + "found  edge off, most  lines lost  wrong before  wrong after  unread after")
            for notice in notices {
                var (hits, off, lost, before, after, unread) = (0, 0.0, 0, 0, 0, 0)
                for picture in pictures {
                    let (image, edge) = covered(picture.image, title: notice.title, text: notice.body)
                    // Only the top is changed; the rest is as it was read bare, so that a line read otherwise there does not count.
                    let part = edge + 0.01
                    let top = read(image.cropping(to: CGRect(x: 0, y: 0, width: image.width, height: Int(part * Double(image.height))))!).map { Line($0.left, $0.right, $0.y * part, $0.text) }
                    let lines = top.filter { $0.y < edge } + picture.lines.filter { $0.y >= edge }
                    let bare = said(picture.lines, under: nil), raw = said(lines, under: nil)
                    let end = reach(lines), left = end.map { end in lines.filter { $0.y >= end } } ?? lines
                    let now = said(left, under: end)
                    if let end { hits += 1; off = abs(end - edge) > abs(off) ? end - edge : off; lost += lines.count { $0.y >= edge && $0.y < end } } else if say { print("   not found: \(notice.kind) on \(picture.name): \(top.map(\.text))") }
                    func new(_ said: [String: [String]]) -> [String] { said.flatMap { reader, lines in lines.filter { !(bare[reader] ?? []).contains($0) }.map { "\(reader): \($0)" } } }
                    if !new(raw).isEmpty { before += 1 }
                    if !new(now).isEmpty { after += 1; if say { print("   wrong: \(notice.kind) on \(picture.name): \(new(now))") } }
                    if bare.contains(where: { reader, lines in lines.contains { !(now[reader] ?? []).contains($0) } }) { unread += 1 }
                }
                print("  " + notice.kind.padding(toLength: 22, withPad: " ", startingAt: 0) + String(format: "%5d  %+14.3f  %10d  %12d  %11d  %12d", hits, off, lost, before, after, unread))
            }
        }
    }
}
