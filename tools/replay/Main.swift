// Plays a scenario to FrameSink in real time and prints what the player would have been told, what the
// diagnostics log got and what was saved. The scenario format is in docs/developer/replay.md.

import CoreImage
import CoreMedia
import Foundation
import GogglesCore
import os
import Vision

/// The size the screens written as text are drawn at, and where a screen says which it is.
private let size = CGSize(width: 1206, height: 2622)

struct Row { let x, y, light: Double; let text: String; var wide = 0.16 }


final class Screen: @unchecked Sendable {
    nonisolated(unsafe) static var all: [Screen] = []
    private static let context = CIContext()
    /// The milliseconds that the next readings take, whatever their screens say.
    static let took = OSAllocatedUnfairLock(initialState: [Int]())

    let name: String
    var ocr = 300
    var rows: [Row] = []
    /// The frame lines of the War page, from the top: text recognition does not see them.
    var lines: [Double] = []
    /// Filled rectangles under the rows, such as a tab's button: middle and lightness.
    var buttons: [(x: Double, y: Double, light: Double)] = []
    /// The raid's START RAID: where its middle is, and how much of it a hold has filled with orange.
    var start: (y: Double, filled: Double)?
    var picture: URL?
    /// A picture of a whole page is taller than a screen.
    var height = size.height
    private var read: [VNRecognizeTextRequest.Found]?
    /// The screen whose background this one has: the same page, as the stop detector sees it.
    var like: Screen?
    /// Black under its rows, as a page of the game that is scrolled: the ground of the others would stand still.
    var plain = false

    init(name: String) { self.name = name }

    /// The number of the screen as sixteen black or white squares in the top left corner, under the status bar's clock.
    private static func square(_ bit: Int, height: CGFloat) -> CGRect { CGRect(x: CGFloat(bit) * 12, y: height - 12, width: 12, height: 12) }

    static func of(_ image: CIImage) -> Screen {
        var number = 0
        for bit in 0..<16 {
            var grey: UInt8 = 0
            let square = square(bit, height: image.extent.maxY)
            context.render(image, toBitmap: &grey, rowBytes: 1, bounds: CGRect(x: square.midX, y: square.midY, width: 1, height: 1), format: .L8, colorSpace: CGColorSpaceCreateDeviceGray())
            if grey > 127 { number |= 1 << bit }
        }
        return all[number]
    }

    /// The box of a row as Vision gives it: parts of the picture, from its foot.
    private static func box(_ row: Row) -> CGRect { CGRect(x: row.x - row.wide / 2, y: 1 - row.y - 0.006, width: row.wide, height: 0.012) }

    var recorded: Bool { picture?.path.contains("/local/replay/") == true }

    func text() -> [VNRecognizeTextRequest.Found] {
        guard let picture else { return rows.map { .init(boundingBox: Self.box($0), string: $0.text) } }
        if let read { return read }
        // A recording's readings are kept beside its frames, under local/replay only, so a second run recognizes nothing.
        let kept = recorded ? picture.resolvingSymlinksInPath().appendingPathExtension("vision") : nil
        if let kept, let data = try? Data(contentsOf: kept), let rows = try? JSONDecoder().decode([Read].self, from: data) {
            read = rows.map { .init(boundingBox: CGRect(x: $0.box[0], y: $0.box[1], width: $0.box[2], height: $0.box[3]), string: $0.string) }
            return read!
        }
        let request = Vision.VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        try? Vision.VNImageRequestHandler(ciImage: CIImage(contentsOf: picture)!).perform([request])
        read = (request.results ?? []).compactMap { result in result.topCandidates(1).first.map { .init(boundingBox: result.boundingBox, string: $0.string) } }
        if let kept {
            let rows = read!.map { Read(box: [$0.boundingBox.minX, $0.boundingBox.minY, $0.boundingBox.width, $0.boundingBox.height], string: $0.string) }
            try? JSONEncoder().encode(rows).write(to: kept)
        }
        return read!
    }

    private struct Read: Codable { let box: [Double]; let string: String }

    /// The picture, or for a screen written as text its rows as blocks of their lightness on a dark ground that
    /// is its own, so that the stop detector tells the screens apart and the lightness of a name can be measured.
    var image: CIImage {
        let number = Screen.all.firstIndex { $0 === self }!
        var image: CIImage
        if let picture {
            image = CIImage(contentsOf: picture)!
        } else {
            var seed = UInt64(like.flatMap { page in Screen.all.firstIndex { $0 === page } } ?? number) &* 2_654_435_761 | 1
            func grey(_ level: Double) -> CIImage { CIImage(color: CIColor(red: level, green: level, blue: level, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)!) }
            let size = CGSize(width: size.width, height: height)
            image = grey(0).cropped(to: CGRect(origin: .zero, size: size))
            for x in stride(from: 0.0, to: plain ? 0 : size.width, by: 201) {
                for y in stride(from: 0.0, to: size.height, by: 201) {
                    seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
                    image = grey(Double(seed % 40) / 255).cropped(to: CGRect(x: x, y: y, width: 201, height: 201).intersection(image.extent)).composited(over: image)
                }
            }
            for button in buttons {
                image = grey(button.light).cropped(to: CGRect(x: (button.x - 0.2) * size.width, y: (1 - button.y - 0.012) * size.height, width: 0.4 * size.width, height: 0.024 * size.height))
                    .composited(over: image)
            }
            if let start {
                for (colour, width) in [(CIColor(red: 0.35, green: 0.49, blue: 0.36), 0.38), (CIColor(red: 0.68, green: 0.51, blue: 0.19), 0.38 * max(start.filled, 0.06))] {
                    image = CIImage(color: colour).cropped(to: CGRect(x: 0.556 * size.width, y: (1 - start.y - 0.027) * size.height, width: width * size.width, height: 0.054 * size.height))
                        .composited(over: image)
                }
            }
            for row in rows {
                let box = Self.box(row)
                image = grey(row.light).cropped(to: CGRect(x: box.minX * size.width, y: box.minY * size.height, width: box.width * size.width, height: box.height * size.height))
                    .composited(over: image)
            }
            for line in lines {
                let at = (1 - line) * size.height
                image = grey(0).cropped(to: CGRect(x: 0, y: at - 30, width: size.width, height: 60)).composited(over: image)
                image = grey(0.5).cropped(to: CGRect(x: 0, y: at - 2, width: size.width, height: 4)).composited(over: image)
            }
        }
        for bit in 0..<16 {
            let level: CIColor = number & 1 << bit != 0 ? .white : .black
            image = CIImage(color: level).cropped(to: Screen.square(bit, height: image.extent.maxY)).composited(over: image)
        }
        return image
    }

    /// Kept for a screen that is shown again, not for the frames of a recording.
    private var drawn: CVPixelBuffer?
    private var pixels: CVPixelBuffer {
        if let drawn { return drawn }
        let image = image
        var pixels: CVPixelBuffer?
        CVPixelBufferCreate(nil, Int(image.extent.width), Int(image.extent.height), kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pixels)
        Screen.context.render(image, to: pixels!)
        if !name.contains("/") { drawn = pixels }
        return pixels!
    }

    /// Stamped with the host clock at delivery, as a capture's frames are: the app dates a frame by it.
    var frame: CMSampleBuffer {
        let pixels = pixels
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pixels, formatDescriptionOut: &format)
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        var buffer: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pixels, formatDescription: format!, sampleTiming: &timing, sampleBufferOut: &buffer)
        return buffer!
    }
}

private struct Scenario {
    enum Event {
        case show(Screen), screenshots([Screen]), front(Bool), day(String?), freeze(Double), took([Int])
        var screens: [Screen] {
            switch self {
            case .show(let screen): [screen]
            case .screenshots(let screens): screens
            case .front, .day, .freeze, .took: []
            }
        }
    }
    var events: [(at: Double, what: Event)] = []
    /// `count` is how many printed lines of the span have to hold `part`; nil is one or more.
    var checks: [(count: Int?, from: Double, to: Double, part: String)] = []
    var receipts = false
    var lists: [Wishlist] = []
    var wars: WarLog?
    var settings: [String: String] = [:]
    var end = 10.0

    init(_ url: URL) throws {
        var named: [String: Screen] = [:]
        var current: Screen?
        func screen(_ name: String, ocr: [Substring] = []) -> Screen {
            let screen = named[name] ?? Screen(name: name)
            if named[name] == nil { (named[name], Screen.all) = (screen, Screen.all + [screen]) }
            if let ms = ocr.first(where: { $0.hasPrefix("ocr=") }) { screen.ocr = Int(ms.dropFirst(4))! }
            if let tall = ocr.first(where: { $0.hasPrefix("height=") }) { screen.height = Double(tall.dropFirst(7))! }
            return screen
        }
        func file(_ path: Substring) -> URL { URL(fileURLWithPath: String(path), relativeTo: url.deletingLastPathComponent()).absoluteURL }
        for (number, line) in try String(contentsOf: url, encoding: .utf8).split(separator: "\n").enumerated() {
            let word = line.split(separator: " ")
            guard let first = word.first, !first.hasPrefix("#") else { continue }
            if let x = Double(first), word.count > 3, let current {
                current.rows.append(Row(x: x, y: Double(word[1])!, light: Double(word[2])!, text: word.dropFirst(3).joined(separator: " ")))
                continue
            }
            switch first {
            case "screen": current = screen(String(word[1]), ocr: Array(word.dropFirst(2)))
            case "picture":
                let picture = screen(String(word[1]), ocr: Array(word.dropFirst(3)))
                picture.picture = file(word[2])
            case "frames":
                // The pictures of a folder, in the order of their names, as a recording at so many a second.
                let folder = file(word[2]), at = Double(word[1])!, rate = Double(word[3])!
                let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".jpg") || $0.hasSuffix(".png") }.sorted()
                for (index, name) in names.enumerated() {
                    let frame = screen("\(folder.lastPathComponent)/\(name)", ocr: Array(word.dropFirst(4)))
                    frame.picture = folder.appendingPathComponent(name)
                    events.append((at + Double(index) / rate, .show(frame)))
                }
            case "at": events.append((Double(word[1])!, .show(screen(String(word[2])))))
            case "moving":
                // A page on which something moves: the system goes on sending its frame.
                for at in stride(from: Double(word[1])!, to: Double(word[2])!, by: 0.5) { events.append((at, .show(screen(String(word[3]))))) }
            case "screenshots": events.append((Double(word[1])!, .screenshots(word.dropFirst(2).map { screen(String($0)) })))
            case "day": events.append((Double(word[1])!, .day(word[2] == "none" ? nil : String(word[2]))))
            // A list as the app's files have it, on one line.
            case "wishlist": lists.append(Wishlist.read(Data(line.dropFirst(first.count).utf8))!)
            // The wars the player has at the start: a wars.json of the app's.
            case "wars": wars = try JSONDecoder().decode(WarLog.self, from: Data(contentsOf: file(word[1])))
            case "setting": settings[String(word[1])] = String(word[2])
            case "front": events.append((Double(word[1])!, .front(word[2] == "on")))
            // The app stands still where it reads, for so many seconds: what was to happen then happens after.
            case "freeze": events.append((Double(word[1])!, .freeze(Double(word[2])!)))
            case "line": current!.lines.append(Double(word[1])!)
            case "plain": current!.plain = true
            case "wide": current!.rows[current!.rows.count - 1].wide = Double(word[1])!
            case "like": current!.like = named[String(word[1])]!
            case "button": current!.buttons.append((Double(word[1])!, Double(word[2])!, Double(word[3])!))
            case "start": current!.start = (Double(word[1])!, Double(word[2])!)
            case "expect", "never", "once":
                checks.append((["expect": nil, "never": 0, "once": 1][String(first)]!, Double(word[1])!, Double(word[2]) ?? .infinity,
                               String(line.split(separator: " ", maxSplits: 3)[3])))
            case "receipts": receipts = true
            case "took": events.append((Double(word[1])!, .took(word.dropFirst(2).map { Int($0)! })))
            case "end": end = Double(word[1])!
            default: fatalError("\(url.lastPathComponent):\(number + 1): not understood: \(line)")
            }
        }
        events.sort { $0.at < $1.at }
    }
}

@main enum Replay {
    nonisolated(unsafe) private static var started = Date()
    nonisolated(unsafe) private static var said: [(at: Double, line: String)] = []
    private static let lock = NSLock()

    static func out(_ line: String) {
        lock.lock()
        defer { lock.unlock() }
        let at = Date().timeIntervalSince(started)
        said.append((at, line))
        print(String(format: "%6.1f ", at) + line)
    }

    static func main() throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        // The sink writes its log to the Documents folder: never the one of whoever runs this.
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        guard let home = ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"], documents.path.hasPrefix(home) else {
            fatalError("run through tools/replay/run.py")
        }
        try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
        let scenario = try Scenario(URL(fileURLWithPath: CommandLine.arguments[1]))
        // What the app stored in an earlier run, such as the notices it sent, is no part of this one.
        UserDefaults.standard.removePersistentDomain(forName: ProcessInfo.processInfo.processName)
        // Held for this run only: diagnostics on, so that the log lines are written, and every tab on.
        UserDefaults.standard.register(defaults: [FrameSink.diagnosticsKey: true, Part.kingdom.key: true, "part-raids": true])
        // A number as the app saves one.
        UserDefaults.standard.register(defaults: scenario.settings.mapValues { Double($0) ?? $0 as Any })
        WishlistStore.update { $0 = scenario.lists }
        if let wars = scenario.wars { WarStore.start(with: wars) }
        // Drawn before the clock starts.
        // A recording's frames are drawn as they are due: hundreds of whole screens do not fit in memory.
        for event in scenario.events { for screen in event.what.screens where !screen.name.contains("/") { _ = screen.frame } }
        // The Mac's first recognition can take minutes, which the phone's times do not hold.
        if let screen = Screen.all.first(where: { $0.picture != nil && !$0.recorded }) { _ = screen.text() }
        // Every frame of a recording is read now, so that no reading stalls in the run and a second run reads nothing.
        for screen in Screen.all where screen.recorded { autoreleasepool { _ = screen.text() } }
        let sink = FrameSink()
        let rows = OSAllocatedUnfairLock(initialState: Set(sink.harnessRows()))
        let tell: @Sendable () -> Void = { [weak sink] in
            guard let sink else { return }
            let now = sink.harnessRows()
            let new = rows.withLock { before in
                defer { before = Set(now) }
                return now.filter { !before.contains($0) }
            }
            new.forEach(out)
        }
        sink.onUpdate = { _, _, _ in tell() }
        sink.onRank = { _ in tell() }
        sink.onWar = { _ in tell() }
        Thread.detachNewThread { play(scenario, to: sink) }
        RunLoop.main.run()
    }

    /// An older app's answer has no `headless` and no `notEnglish`.
    private static func headless(_ result: Any) -> String {
        Mirror(reflecting: result).children.map { child in
            child.label == "headless" ? ", headless \(child.value)" : child.label == "notEnglish" && child.value as? Bool == true ? ", not in English" : ""
        }.joined()
    }

    private static func play(_ scenario: Scenario, to sink: FrameSink) {
        started = Date()
        func wait(until at: Double) { Thread.sleep(forTimeInterval: max(at - Date().timeIntervalSince(started), 0)) }
        sink.reset()
        for event in scenario.events {
            wait(until: event.at)
            switch event.what {
            case .screenshots(let screens):
                out("shots \(screens.map(\.name).joined(separator: " "))")
                let done = DispatchSemaphore(value: 0)
                Task.detached {
                    let result = await sink.read(screenshots: screens.map(\.image))
                    out("gave  names \(result.names), record days \(result.days.count), undated \(result.undated), war pairs \(result.pairs)\(headless(result))")
                    done.signal()
                }
                done.wait()
            case .day(let day):
                out("day \(day ?? "none")")
                let done = DispatchSemaphore(value: 0)
                Task.detached {
                    let result = await sink.finishUndated(day: day)
                    out("filed record days \(result.days.count), not saved \(result.notSaved)")
                    done.signal()
                }
                done.wait()
            case .front(let on):
                out("front \(on ? "on" : "off")")
                sink.harnessFront(on)
            case .freeze(let seconds):
                out("freeze \(Int(seconds)) s")
                sink.queue.async { Thread.sleep(forTimeInterval: seconds) }
            case .took(let times): Screen.took.withLock { $0 = times }
            case .show(let screen):
                if !screen.name.contains("/") { out("shown \(screen.name)") }
                // A still screen sends no second frame.
                sink.looks.async { sink.deliver(screen.frame) }
            }
        }
        wait(until: scenario.end)
        sink.end(status: "capture stopped")
        let limit = Date().addingTimeInterval(120)
        while !lock.withLock({ said.contains { $0.line.hasSuffix(" capture ended") } }) {
            guard Date() < limit else { fatalError("the capture did not end within 120 s") }
            Thread.sleep(forTimeInterval: 0.2)
        }
        // A notice may still wait to be shown.
        Thread.sleep(forTimeInterval: UNUserNotificationCenter.longestWait)
        var failed = 0
        for check in scenario.checks {
            // The log repeats every notice's words; only a check that names that line counts it.
            let logs = check.part.contains("notice sent")
            let seen = lock.withLock { said.count { $0.at >= check.from && $0.at <= check.to && $0.line.contains(check.part) && (logs || !$0.line.contains("notice sent [")) } }
            if check.count.map({ seen != $0 }) ?? (seen == 0) {
                failed += 1
                print("FAIL  \(check.count.map { $0 == 0 ? "never" : "once" } ?? "expected") \(check.from)-\(check.to) s, seen \(seen): \(check.part)")
            }
        }
        if scenario.receipts {
            // A receipt says "this stop is taken": one for a kept stop at most, or they come in a clump.
            var given = 0, clumped = 0
            for said in lock.withLock({ said }) {
                if said.line.contains("stop: frame kept") { given = 0 }
                if said.line.contains("TOLD  Picture taken") {
                    given += 1
                    if given > 1 { clumped += 1 }
                }
            }
            if clumped > 0 {
                failed += 1
                print("FAIL  receipts: \(clumped) came for a stop that had one, or after a later stop was kept")
            }
        }
        print("\(scenario.checks.count + (scenario.receipts ? 1 : 0)) checks, \(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }
}
