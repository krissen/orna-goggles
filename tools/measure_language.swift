// Says in which pictures the app would tell that Orna is not in English (OtherLanguage in GogglesCore), and how many of
// the others are item pages in English. The app's own code is compiled in, and the text is read as the app reads it:
//
//   swiftc -O -parse-as-library Sources/GogglesCore/*.swift tools/measure_language.swift -o local/measure_language
//   local/measure_language --save local/languages/read.jsonl local/languages
//   local/measure_language local/languages/read.jsonl
//
// It takes pictures, recordings (a frame each second, or --every SECONDS), folders of both with the folders in them, and
// .jsonl files that --save wrote, which need no reading and so try a changed rule in no time. --lines prints the text of each
// with the left edge, middle, height on the screen (0 is the top) and height of every line. A file of the app's screen texts
// (screen.txt) has no places, and is not taken.
//
// Each picture told of gets a row, "TOLD file@seconds", and each page in English whose item has a name with letters that no
// English name has a row "NAME file@seconds: name". The last row counts pictures, those told of, those that read as an
// item in English, and those that are both, which is always an error. A folder of the game in English must give none told of.

import AVFoundation
import CoreImage
import Foundation
import Vision

// Compiled by hand there is no bundle; names are looked up in the one of the repository the tool is run from.
extension Bundle { static var module: Bundle { Bundle(path: "Sources/GogglesCore/Resources") ?? .main } }

struct Reading: Codable {
    var name: String
    var lines: [Line]
    struct Line: Codable { var x, y, w, h: Double; var text: String }

    var found: [(box: CGRect, text: String)] { lines.map { (CGRect(x: $0.x, y: $0.y, width: $0.w, height: $0.h), $0.text) } }
}

@main struct MeasureLanguage {
    static let context = CIContext()

    static func read(_ image: CIImage, name: String) -> Reading? {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        do { try VNImageRequestHandler(ciImage: image).perform([request]) } catch { return nil }
        let found = CostLine.texts(of: request.results ?? [], size: image.extent.size)
        func short(_ value: CGFloat) -> Double { (Double(value) * 10000).rounded() / 10000 }
        return Reading(name: name, lines: found.map { .init(x: short($0.box.minX), y: short($0.box.minY), w: short($0.box.width), h: short($0.box.height), text: $0.text) })
    }

    static func main() async {
        setvbuf(stdout, nil, _IOLBF, 0)
        var (paths, every, save, lines) = ([String](), 1.0, String?.none, false)
        var arguments = CommandLine.arguments.dropFirst()
        func usage(_ problem: String? = nil) -> Never {
            print("usage: measure_language [--every SECONDS] [--save FILE.jsonl] [--lines] PICTURE|RECORDING|FOLDER|FILE.jsonl...   (built as the head of tools/measure_language.swift says)")
            if let problem { print(problem) }
            exit(problem == nil ? 0 : 2)
        }
        if !Set(arguments).isDisjoint(with: ["-h", "--help"]) { usage() }
        while let argument = arguments.popFirst() {
            switch argument {
            case "--every":
                guard let value = arguments.popFirst().flatMap(Double.init), value > 0 else { usage("--every takes seconds") }
                every = value
            case "--save":
                guard let file = arguments.popFirst() else { usage("--save takes a file") }
                save = file
            case "--lines": lines = true
            case _ where argument.hasPrefix("-"): usage("unknown argument \(argument)")
            default: paths.append(argument)
            }
        }
        if paths.isEmpty { usage("nothing to read") }
        let (pictures, recordings) = (["jpg", "jpeg", "png", "heic"], ["mp4", "mov"])
        let files = paths.flatMap { path -> [String] in
            guard let inside = FileManager.default.enumerator(atPath: path), (try? FileManager.default.contentsOfDirectory(atPath: path)) != nil else { return [path] }
            return inside.compactMap { $0 as? String }.filter { (pictures + recordings).contains(($0 as NSString).pathExtension.lowercased()) }.sorted().map { "\(path)/\($0)" }
        }
        if let save, !FileManager.default.createFile(atPath: save, contents: nil) { usage("\(save) cannot be written") }
        let out = save.flatMap { FileHandle(forWritingAtPath: $0) }
        var (count, told, english, both, failed) = (0, 0, 0, 0, 0)
        func judge(_ reading: Reading?) {
            guard let reading else { failed += 1; return }
            count += 1
            if let out, let data = try? JSONEncoder().encode(reading) { out.write(data + Data("\n".utf8)) }
            let screen = ItemScreen(lines: reading.lines.map(\.text)), item = screen != nil
            if let name = screen?.displayName, Catalog.bundled.isForeign(name) { print("NAME \(reading.name): \(name)") }
            let other = OtherLanguage.isItem(reading.found)
            if other { told += 1; print("TOLD \(reading.name)\(item ? " READS AS ENGLISH" : "")") }
            if item { english += 1 }
            if item, other { both += 1 }
            if lines {
                print("== \(reading.name)")
                for line in reading.lines { print(String(format: "%.3f %.3f %.3f %.4f  ", line.x, line.x + line.w / 2, 1 - line.y - line.h / 2, line.h) + line.text) }
            }
        }
        // A few at a time: Vision takes more than one picture at once, and the order of the rows is kept.
        for start in stride(from: 0, to: files.count, by: 6) {
            await withTaskGroup(of: (Int, [Reading?]).self) { group in
                for (index, file) in files[start..<min(start + 6, files.count)].enumerated() {
                    group.addTask {
                        let kind = (file as NSString).pathExtension.lowercased()
                        if kind == "jsonl" {
                            guard let text = try? String(contentsOfFile: file, encoding: .utf8) else { return (index, [nil]) }
                            return (index, text.split(separator: "\n").map { try? JSONDecoder().decode(Reading.self, from: Data($0.utf8)) })
                        }
                        if !recordings.contains(kind) {
                            return (index, [CIImage(contentsOf: URL(fileURLWithPath: file)).flatMap { read($0, name: file) }])
                        }
                        let asset = AVURLAsset(url: URL(fileURLWithPath: file))
                        guard let length = try? await asset.load(.duration).seconds else { return (index, [nil]) }
                        let frames = AVAssetImageGenerator(asset: asset)
                        frames.appliesPreferredTrackTransform = true
                        (frames.requestedTimeToleranceBefore, frames.requestedTimeToleranceAfter) = (.zero, .zero)
                        var found: [Reading?] = []
                        for second in stride(from: 0, to: length, by: every) {
                            // The last moment of a recording may have no frame.
                            guard let frame = try? await frames.image(at: CMTime(seconds: second, preferredTimescale: 600)).image else { continue }
                            found.append(read(CIImage(cgImage: frame), name: String(format: "\(file)@%.2f", second)))
                        }
                        return (index, found.isEmpty ? [nil] : found)
                    }
                }
                var found: [Int: [Reading?]] = [:]
                for await (index, readings) in group { found[index] = readings }
                for index in found.keys.sorted() { found[index]!.forEach(judge) }
            }
        }
        print("\(count) pictures, \(told) told of, \(english) items in English, \(both) both; \(failed) not read")
    }
}
