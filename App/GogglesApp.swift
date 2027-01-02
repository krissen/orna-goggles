// The app: starts the screen capture, reads each frame, assesses the item and shares its name with the keyboard.

import AudioToolbox
import CoreImage
import GogglesCore
@preconcurrency import ScreenCaptureKit
import PhotosUI
import os
import SwiftUI
import UserNotifications
import Vision

@main
struct GogglesApp: App {
    /// Gives the keyboard the words of the game's item names, which its autocorrection must leave alone.
    init() {
        NoticeActions.shared.register()
        SystemReports.start()
        if !IntroStore.isDue { IntroStore.seen() }
        // Saved as it stands before anything else is written: it is on where the app was used before, and off in a new installation.
        SharedStore.typesOnTouch = SharedStore.typesOnTouch
        SharedStore.diagnostics = UserDefaults.standard.bool(forKey: FrameSink.diagnosticsKey)
        // Builds before 2027-01-01 kept one until the app had been opened.
        if !SharedStore.diagnostics { SharedStore.removeKeyboardLog() }
        Self.shareLanguage()
        // Files that could not be read are kept for 90 days.
        RaidStore.removeOld()
        RankStore.removeOld()
        WarStore.removeOld()
        WishlistStore.removeOld()
        FrameSink.readItems.removeOld()
        WarStore.joinDoubles()
        WarStore.respell()
        Part.adopt(hasWars: !WarStore.load().wars.isEmpty)
        let words = Set(Catalog.bundled.items.flatMap { $0.name.lowercased().split { !$0.isLetter }.map(String.init) })
        if words != SharedStore.names {
            SharedStore.names = words
            FrameSink.note("keyboard: \(words.count) words of item names shared")
        }
        #if DEBUG
        // For tools/icon_probe.sh: a notification a few seconds after launch, to see the icon it is shown with.
        if CommandLine.arguments.contains("-testNotification") {
            let content = UNMutableNotificationContent()
            content.title = "Icon test"
            FrameSink.send(content, kind: nil, id: "icon-test", trigger: UNTimeIntervalNotificationTrigger(timeInterval: 6, repeats: false))
        }
        #endif
    }
    /// Tells the keyboard which language the app runs in, which the extension is not told by iOS.
    private static func shareLanguage() {
        guard let language = Bundle.main.preferredLocalizations.first, language != SharedStore.language else { return }
        SharedStore.language = language
        FrameSink.note("keyboard: texts in \(language)")
    }

    @StateObject private var capture = Capture()
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var actions = NoticeActions.shared
    @State private var open = Part.start
    @State private var showsIntro = IntroStore.isDue
    // Named here so that the tabs follow the switches.
    @AppStorage(Part.inventory.key) private var inventory = Part.inventory.onByDefault
    @AppStorage(Part.record.key) private var record = Part.record.onByDefault
    @AppStorage(Part.kingdom.key) private var kingdom = Part.kingdom.onByDefault
    @AppStorage(RaidLog.key) private var countsRaids = false

    var body: some Scene {
        WindowGroup {
            // The things the app does are its tabs. The settings are behind the gear on each.
            TabView(selection: $open) {
                let _ = (inventory, record, kingdom, countsRaids)
                ForEach(Part.tabs(open: open), id: \.self) { part in
                    Tab(Self.title(part), systemImage: Self.image(part), value: part) {
                        NavigationStack {
                            page(part).toolbar { gear }
                                // Turned off behind this tab's own gear: left as soon as the settings are.
                                .onAppear { if !part.hasTab() { open = .start } }
                        }
                    }
                }
            }
            // Asked at launch, or when the introduction is closed: asked together with the system picker, the prompt never appeared.
            .task { if !showsIntro { await capture.requestNotifications() } }
            .sheet(isPresented: $showsIntro, onDismiss: {
                FrameSink.note("intro: closed")
                IntroStore.seen()
                Task { await capture.requestNotifications() }
            }) { IntroView() }
            .onChange(of: actions.readAgain, initial: true) { _, war in if war != nil { open = .kingdom } }
            .onChange(of: actions.side, initial: true) { _, side in if side != nil { open = .kingdom } }
            .onChange(of: actions.part, initial: true) { _, part in if let part { (open, actions.part) = (part, nil) } }
            // On the way in or out, "inactive", it stays as it was.
            .onChange(of: scenePhase, initial: true) { _, phase in if phase != .inactive { capture.inFront(phase == .active) } }
            .onChange(of: scenePhase) { _, phase in if phase == .background { FrameSink.readItems.flush() } }
            .onChange(of: scenePhase, initial: true) { _, phase in capture.app(phase == .active ? "active" : phase == .inactive ? "inactive" : "background") }
            .onChange(of: scenePhase) { _, phase in if phase == .active { Self.shareLanguage() } }
            .onChange(of: scenePhase, initial: true) { _, phase in if phase == .active { NoticeActions.clearDelivered() } }
            .screenshotResult(capture)
            .sheet(isPresented: $actions.showsSettings) {
                NavigationStack {
                    NoticeSettings().toolbar { Button("Done") { actions.showsSettings = false } }
                }
            }
            .modifier(NoticeBar())
            .themed()
        }
    }

    private static func title(_ part: Part) -> LocalizedStringKey {
        switch part {
        case .start: "Start"
        case .inventory: "Inventory"
        case .record: "Record"
        case .kingdom: "Kingdom"
        }
    }

    private static func image(_ part: Part) -> String {
        switch part {
        case .start: "eyeglasses"
        case .inventory: "backpack"
        case .record: "chart.line.uptrend.xyaxis"
        case .kingdom: "shield.lefthalf.filled"
        }
    }

    @ViewBuilder private func page(_ part: Part) -> some View {
        switch part {
        case .start: StartView(capture: capture) { open = $0 }
        case .inventory: InventoryView(capture: capture)
        case .record: RankView(capture: capture) { open = .start }
        case .kingdom: KingdomView(capture: capture)
        }
    }

    @ToolbarContentBuilder private var gear: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            NavigationLink { SettingsView(capture: capture) } label: { Label("Settings", systemImage: "gearshape") }
        }
    }
}

extension View {
    /// Asks for the day of screenshots of the record that carry none.
    func screenshotResult(_ capture: Capture) -> some View {
        sheet(isPresented: Binding(get: { capture.asksDay }, set: { capture.asksDay = $0 }),
              onDismiss: { let day = capture.chosenDay; Task { await capture.finishScreenshots(day: day) } }) {
            DayQuestion { capture.chosenDay = $0; capture.asksDay = false }
        }
    }
}

/// Asks which day screenshots without a date of their own were taken. No day is chosen beforehand, so that
/// none is saved by a tap that was not meant as an answer.
struct DayQuestion: View {
    /// The day, or nil for Cancel.
    let answer: (String?) -> Void
    @State private var days: Set<DateComponents> = []

    var body: some View {
        NavigationStack {
            ThemedForm {
                Section {
                    // The range ends on today: the calendar takes the whole day of its bound.
                    MultiDatePicker("Which day?", selection: $days, in: ..<Date.now)
                        // It can hold several days: the one tapped last is the answer.
                        .onChange(of: days) { old, new in if new.count > 1 { days = new.subtracting(old) } }
                } footer: {
                    Text("These screenshots of the player record carry no date. Choose the day they were taken.").footerFont()
                }
            }
            .themedTitle("Which day?")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { answer(nil) } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        answer(days.first.flatMap { Calendar.current.date(from: $0) }.map { RankLog.day(of: $0) })
                    }
                    .disabled(days.count != 1)
                }
            }
        }
    }
}

@MainActor
final class Capture: NSObject, ObservableObject {
    @Published var status = Catalog.bundled.items.isEmpty ? Capture.noCatalog : String(localized: "Idle")
    /// Without the catalog nothing can be assessed, and the player must be told why nothing happens.
    static let noCatalog = String(localized: "No item catalog in this build. See Building in the README.")
    @Published var frames = 0
    /// The item read last, kept between runs.
    @Published var item = LastItem.load()
    @Published var lastItem = LastItem.load()?.name ?? "–"
    @Published var lastScan: Scan?
    @Published var isCapturing = false
    /// The last press on Start did not start a capture; the page shows and says it.
    @Published var failed = false
    @Published var notifications = String(localized: "not asked")
    @Published var notificationsAllowed = false
    @Published var seen = "–"
    /// Written once at the start, so that misread lines saved by an earlier build are merged.
    @Published var rank = RankStore.update { _ in }
    @Published var wars = WarStore.load()
    /// Counts the banners saved, so that the picture on the record page is read again.
    @Published var banners = 0
    /// Screenshots of the record without a date wait for the player to say their day.
    @Published var asksDay = false
    var chosenDay: String?
    /// What has been read from the screenshots chosen last, until it is told.
    private var told: (opened: Int, chosen: Int, names: [String], pairs: Int, headless: Bool, notEnglish: Bool)?

    override init() {
        super.init()
        sink.onScan = { [weak self] scan in Task { @MainActor in self?.lastScan = scan } }
        sink.onUpdate = { [weak self] frames, item, seen in
            Task { @MainActor in
                self?.frames = frames
                self?.seen = seen
                if let item { self?.lastItem = item }
            }
        }
        sink.onItem = { [weak self] item in Task { @MainActor in self?.item = item } }
        sink.onRank = { [weak self] log in Task { @MainActor in self?.rank = log } }
        sink.onWar = { [weak self] log in Task { @MainActor in self?.wars = log } }
        sink.onBanner = { [weak self] in Task { @MainActor in self?.banners += 1 } }
    }

    /// Reads the pictures in the order they were chosen, as the frames of one capture.
    func read(screenshots: [PhotosPickerItem]) async {
        var images: [CIImage] = []
        for item in screenshots {
            if let data = try? await item.loadTransferable(type: Data.self), let image = CIImage(data: data) { images.append(image) }
        }
        FrameSink.note("screenshots: \(images.count) of \(screenshots.count) opened")
        let found = await sink.read(screenshots: images)
        FrameSink.note("screenshots read: \(found.names.count) items, \(Int(found.pairs)) war pairs, \(found.days.count) days of the record, \(Int(found.undated)) without a date")
        rank = RankStore.load()
        wars = WarStore.load()
        told = (images.count, screenshots.count, found.names, found.pairs, found.headless, found.notEnglish)
        chosenDay = nil
        if found.undated > 0 {
            FrameSink.note("screenshots: asks which day")
            asksDay = true
        } else { tell(days: found.days, notSaved: 0) }
    }

    /// Saves the screenshots that waited for a day, or with nil leaves them unsaved, and tells what was read.
    func finishScreenshots(day: String?) async {
        let done = await sink.finishUndated(day: day)
        FrameSink.note("screenshots without a date: \(day == nil ? "no day given" : "day given"), \(Int(done.notSaved)) not saved")
        rank = RankStore.load()
        tell(days: done.days, notSaved: done.notSaved)
    }

    /// Said in the app's notice: nothing else on the page changes when pictures are read, and a notification is not shown while the app is open.
    private func tell(days: [String], notSaved: Int) {
        guard let told else { return }
        self.told = nil
        var lines = [String(localized: "\(told.opened) of \(told.chosen) screenshots could be opened.")]
        if !told.names.isEmpty { lines.append(String(localized: "Items: \(told.names.joined(separator: ", ")).")) }
        let (noRecord, noWars) = (RankStore.file.lastReadFailed, WarStore.file.lastReadFailed)
        if noRecord, !days.isEmpty || notSaved > 0 { lines.append(KeptKind.record.locked) }
        if noWars { lines.append(KeptKind.wars.locked) }
        for day in days where !noRecord {
            let count = rank.measurements.last { $0.day == day }?.stats.count ?? 0
            lines.append(String(localized: "Player record of \(day): \(count) values saved."))
        }
        if notSaved > 0 { lines.append(String(localized: "\(notSaved) screenshots of the player record had no date and were not saved.")) }
        // The war of the screenshots is the newest in the log. A war has each duel in both lists.
        if told.pairs > 0, let war = wars.wars.last?.war {
            let (attack, defence) = war.sizes
            if attack != defence, war.unplaced == 0 {
                lines.append(String(localized: "Kingdom war, saved under Kingdom: \(attack) pairs in Attack and \(defence) in Defense. A war has as many in both, so not all were read."))
            } else {
                lines.append(String(localized: "Kingdom war: \(told.pairs) pairs read, saved under Kingdom."))
                if !war.isComplete { lines.append(String(localized: "The ends of both lists were not seen, so there may be more pairs.")) }
            }
        }
        if told.notEnglish {
            lines.append(OtherLanguage.detail)
        } else if told.names.isEmpty, told.headless {
            lines.append(String(localized: "An item screenshot starts below the item's name. Take it from the top of the item, with “Inventory” showing."))
        } else if told.names.isEmpty, days.isEmpty, notSaved == 0, told.pairs == 0, !noWars { lines.append(String(localized: "No item, player record or kingdom war was found in them.")) }
        let nothing = told.names.isEmpty && days.isEmpty && notSaved == 0 && told.pairs == 0 && !noWars
        Notices.shared.show(Notice(nothing && told.notEnglish ? OtherLanguage.title : nothing ? String(localized: "Nothing was found in the screenshots.") : String(localized: "Screenshots read"),
                                   detail: lines.joined(separator: "\n"), failed: nothing || told.opened < told.chosen || notSaved > 0 || noWars || noRecord && !days.isEmpty))
        status = lines.dropFirst().joined(separator: " ")
    }

    func requestNotifications() async {
        do {
            let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .providesAppNotificationSettings])
            notificationsAllowed = granted
            notifications = granted ? String(localized: "allowed") : String(localized: "denied")
            FrameSink.note("notifications \(granted ? "allowed" : "denied")")
        } catch {
            notifications = String(localized: "error: \(error.localizedDescription)")
            FrameSink.note("notifications request failed: \(FrameSink.code(error))")
        }
    }

    private let picker = SCContentSharingPicker.shared
    private let sink = FrameSink()

    func inFront(_ on: Bool) { sink.inFront(on) }
    func choose(_ name: String) { sink.choose(name) }
    func app(_ state: String) { sink.app(state) }
    private var stream: SCStream?

    func start() {
        FrameSink.note("capture: start pressed")
        Place.shared.refresh()
        if !picker.isActive {
            picker.add(self)
            picker.isActive = true
        }
        picker.present()
    }

    func stop() {
        Task {
            // Let go of the stream first: a stop asked for here is not to be told as one by iOS.
            let old = stream
            stream = nil
            try? await old?.stopCapture()
            isCapturing = false
            FrameSink.note("capture stopped")
            status = String(localized: "Stopped")
            sink.end(status: "capture stopped")
        }
    }

    /// Told over the game, since the player sees nothing else of it. The app may have nothing to run for once the
    /// capture has ended, so time is asked for until the system has taken the notice.
    private static func tellStopped() {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Capture stopped")
        content.body = String(localized: "Start it again in Goggles.")
        content.sound = .default
        let time = UIApplication.shared.beginBackgroundTask()
        FrameSink.send(content, kind: .captureStopped, id: "capture-stopped") { error in
            if let error { FrameSink.note("notice refused: \(FrameSink.code(error))") }
            Task { @MainActor in UIApplication.shared.endBackgroundTask(time) }
        }
    }

    fileprivate func begin(with filter: SCContentFilter) async {
        if stream != nil { FrameSink.note("capture: replaces the one running") }
        let old = stream
        stream = nil
        try? await old?.stopCapture()
        sink.reset()
        let config = SCStreamConfiguration()
        do {
            let new = SCStream(filter: filter, configuration: config, delegate: self)
            try new.addStreamOutput(sink, type: .screen, sampleHandlerQueue: sink.looks)
            try await new.startCapture()
            FrameSink.note("capture started")
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["capture-stopped"])
            stream = new
            isCapturing = true
            failed = false
            status = Catalog.bundled.items.isEmpty ? Self.noCatalog : String(localized: "Capturing. Switch to Orna.")
        } catch {
            // The capture this one was to replace is stopped by now.
            isCapturing = false
            // Saying no to the system's question is not a failure.
            if (error as? SCStreamError)?.code == .userDeclined {
                status = String(localized: "Stopped")
                return FrameSink.note("capture: the player declined: \(FrameSink.code(error))")
            }
            status = String(localized: "Start failed: \(error.localizedDescription)")
            FrameSink.note("capture start failed: \(FrameSink.code(error))")
            Notices.shared.show(Notice(status, failed: true))
            failed = true
        }
    }
}

extension Capture: SCContentSharingPickerObserver, SCStreamDelegate {
    nonisolated func contentSharingPicker(
        _ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?
    ) {
        Task { @MainActor in await begin(with: filter) }
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        FrameSink.note("capture: the system's picker was cancelled")
    }

    nonisolated func contentSharingPickerStartDidFailWithError(_ error: Error) {
        Task { @MainActor in
            status = String(localized: "Picker failed: \(error.localizedDescription)")
            FrameSink.note("capture: the system's picker failed: \(FrameSink.code(error))")
            Notices.shared.show(Notice(status, failed: true))
            failed = true
        }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor in
            // A late word about a stream that has since been replaced says nothing about the one running.
            guard stream === self.stream else { return }
            // A lock and the player's stop in iOS's own controls come with the same code, so both are told.
            let byPlayer = (error as? SCStreamError)?.code == .userStopped
            FrameSink.note("capture stopped\(byPlayer ? " by the player or by a lock" : " by the system"): \(FrameSink.code(error))")
            sink.end(status: byPlayer ? "capture stopped" : "capture stopped: \(error.localizedDescription)")
            self.stream = nil
            isCapturing = false
            status = byPlayer ? String(localized: "Stopped") : String(localized: "Stopped by system: \(error.localizedDescription)")
            Self.tellStopped()
        }
    }
}

/// How a stop is told to the player while the game is in front. Which ways get through is found out on the phone.
enum StopSignal: String, CaseIterable {
    case none, silent, sound, vibration

    /// Until the player has chosen: nothing. One who has chosen has the choice stored, and keeps it.
    static let standard = StopSignal.none
}

/// When a stop is told.
enum StopSignalTime: String {
    /// As its picture is taken, while the War page has been seen within `recent` seconds; else once it is read.
    case atOnce
    case whenRead

    static let standard = StopSignalTime.atOnce
    /// Measured with tools/measure_stop_signals.py: 161 of 193 stops of the page come this soon after it was seen, 160 of
    /// them within 10 s, and no later one does. The other 32 have another screen or nothing read before them.
    static let recent = 20.0
}

/// How often the phone vibrates for a stop. Three times is the war's own, and is never offered for a stop.
enum StopVibration: String {
    case once, twice

    static let standard = StopVibration.once
    var times: Int { self == .once ? 1 : 2 }
}

/// Receives frames on its own queue, runs OCR every two seconds and publishes the result.
/// While the item on screen has no exact quality it may be adorned, and OCR runs twice a second
/// so that no adornment row scrolls past unread.
final class FrameSink: NSObject, SCStreamOutput, @unchecked Sendable {
    static let templateKey = "nameTemplate"
    static let diagnosticsKey = "saveDiagnostics"
    /// Off unless chosen: the text of the screen holds whatever is shown, from any app.
    static let screenTextKey = "saveScreenText"
    private static var savesScreen: Bool {
        UserDefaults.standard.bool(forKey: diagnosticsKey) && UserDefaults.standard.bool(forKey: screenTextKey)
    }
    static let stopsKey = "captureByStops"
    static let stopSignalKey = NoticeKind.stopSignalKey
    static let stopSignalTimeKey = "stopSignalTime"
    /// Read so that a switch given as text, as a replay scenario gives it, counts too.
    private static var stopSignalInReadWar: Bool {
        UserDefaults.standard.object(forKey: NoticeKind.stopSignalInReadWarKey) == nil || UserDefaults.standard.bool(forKey: NoticeKind.stopSignalInReadWarKey)
    }
    private static var stopSignalTime: StopSignalTime {
        UserDefaults.standard.string(forKey: stopSignalTimeKey).flatMap(StopSignalTime.init) ?? .standard
    }
    static let stopVibrationKey = "stopVibration"
    private static var stopVibration: StopVibration {
        UserDefaults.standard.string(forKey: stopVibrationKey).flatMap(StopVibration.init) ?? .standard
    }
    /// The longest a notice of the war is held while frames wait to be read, which may call for a newer one.
    private static let warSettles = 2.0
    /// A look at a war is over when no more of it has been read for this long: between two readings of one look
    /// the phone's log showed at most 13 s with nothing waiting.
    private static let lookOver: TimeInterval = 20
    /// Once two readings in a row show another page, what the look gave is told after this long; the look itself goes
    /// on until `lookOver`. In the phone's logs 18 of the 25 returns to the page came within it.
    private static let warLeft: TimeInterval = 5
    static let stopHoldKey = "stopHold"
    static let stopLimitKey = "stopLimit"
    /// Read so that a switch given as text, as a replay scenario gives it, counts too.
    static var byStops: Bool { UserDefaults.standard.object(forKey: stopsKey) == nil || UserDefaults.standard.bool(forKey: stopsKey) }
    /// Where the pictures are read.
    let queue = DispatchQueue(label: "goggles.frames")
    /// Where the frames arrive and are looked at for stops, which a reading under way must not hold up.
    let looks = DispatchQueue(label: "goggles.looks")
    /// Hands the kept stops to `queue` one at a time, so that the screen as it is now is read between two of them.
    private let stops = DispatchQueue(label: "goggles.stops")
    // Touched only on `looks`: the newest frame, whether the reading queue is about to take it, and the stops.
    private var latest: CMSampleBuffer?
    private var arrived = Date.distantPast
    private var delivered = 0
    /// Samples without a picture, and when the last picture came: whether a still page sends anything is not known.
    private var idle = 0
    private var lastFrame: Date?
    /// Whether the app itself is in front: its own pages show the headings and names the reading looks for.
    private var front = false
    private var handed = false
    private var timer: DispatchSourceTimer?
    private var reader = StopReader()
    /// Touched only on the main thread.
    private var background = UIBackgroundTaskIdentifier.invalid
    /// When a reading last found a page that is read by stops, and nil once one finds another screen: a stop soon after is
    /// told before it is read.
    private var pageSeen: (page: ScrolledPage, at: Date)?
    /// Touched only on `looks`: the player record or an adorned item, while it is scrolled and its stops are signalled.
    private var scrolls: ScrolledPage?
    /// When a stop last showed another page than the one before it, and when the newest picture read of the record or an item
    /// was on screen: until that is as late, the stops that follow may be of the other page. Touched only on `looks`.
    private var (pageLeft, pageProven) = (Date.distantPast, Date.distantPast)
    /// Whose stop was read last. Touched only on `looks`.
    private var stopsOf = ScrolledPage.war
    /// Whether the war is told as read: a stop needs no receipt after that. Touched only on `looks`.
    private var warDone = false
    /// Touched only on `looks`: the pages that had just been read to their ends when they were opened.
    private var quietPages: Set<ScrolledPage> = []
    /// Touched only on `looks`: the record has been read to its last line in this visit, which is told.
    private var recordOver = false
    /// Touched only on `looks`: the War page was seen by one of the last readings.
    private var atWar = true
    /// Touched only on `looks`: until then a raid may start, and its started page may only be in a stop.
    private var raidStartBy = Date.distantPast
    /// Touched only on `looks`: what was seen of START RAID, when the frame last looked at came, and the time the looks took.
    private var raidHold = RaidHold()
    private var raidLooked = Date.distantPast, raidLooks = (count: 0, seconds: 0.0), stopLooks = (count: 0, seconds: 0.0)
    /// When the newest stop was kept. Touched only on `looks`.
    private var stopKept = Date.distantPast
    /// Frames that waited when the capture ended, until they are read. Touched only on `looks`.
    private var leftAtEnd = 0
    /// Touched only on `queue`. While stops of the War page are kept, the frames between them are not read.
    private var lastWarStop = Date.distantPast
    var onUpdate: (@Sendable (Int, String?, String) -> Void)?
    var onScan: ((Scan) -> Void)?
    var onItem: ((LastItem) -> Void)?
    var onRank: ((RankLog) -> Void)?
    var onBanner: (() -> Void)?
    var onWar: ((WarLog) -> Void)?

    private var frames = 0
    private var lastOCR = Date.distantPast
    private var announcer = Announcer()
    /// The outcome last written to the log. The core's type: the app compiles the keyboard's copy of the file too.
    private var barOutcome: GogglesCore.ItemOutcome?
    private var lastSeen = Date.distantPast
    private var tracker = Tracker()
    /// The list of the items read.
    static let readItems = ItemFile(url: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("read-items.json"),
                                    note: { FrameSink.note($0) })
    /// The row of the item the tracker holds.
    private var listed: (held: Int, id: UUID)?
    private var raids = RaidReader(names: Catalog.bundled.raids)
    /// The misread lines of the record already said in the log in this capture.
    private var correctedLines: Set<String> = []
    private var waiting: (CMSampleBuffer, Date)?
    /// When the player record last gave something, whether its last section has been in view, and how many
    /// values the player has been told are saved. A look at it ends like one at a war, after `lookOver`.
    private var lastRecord = Date.distantPast
    private var recordEnd = false
    /// Whether the last reading is of the record, and whether its last line has been read in this visit.
    private var recordSeen = false
    private var recordRead = false
    private var recordVisit = PageVisit()
    /// Whether the record had just been read to its last line when it was opened.
    private var recordQuiet = false
    /// Whether the last line is read and that the record is saved is still to be told, and whether this visit has told it.
    private var (recordUntold, recordDone) = (false, false)
    /// The record or the item that is scrolled, the page the last reading was of, and how many readings in a row were of
    /// neither. Touched only on `queue`, like the two below.
    private var scrolled, followed: ScrolledPage?
    private var awayFromPage = 0
    /// When the picture read last was on screen, and the tracker's count of items at the reading before.
    private var lastShown = Date.distantPast
    private var announced = 0
    /// Whether the item of the reading before had adornments to scroll through.
    private var itemAwaited = false
    private var recordTold = 0
    private var recordLook = 0
    /// The day of the look under way, and whether it has read a value that is not written yet.
    private var recordDay: String?
    private var recordUnsaved = false
    /// Whether the ranks have been told in this capture, so that reading them again says so once.
    private var ranksTold = false
    private var (bannerNoted, askewNoted) = (false, false)
    /// The record of the reading under way, the times of the capture's readings and what they are counted from.
    /// Touched only on `queue`.
    private var reading: (record: ReadingRecord, recognised: Date)?
    private var parts: [(name: String, seconds: Double)] = []
    private var slowReadings = SlowReadings()
    private var readingTimes = ReadingTimes()
    private var readings = 0
    private var lastReadingEnded: Date?
    private var captureBegan = Date()
    /// What iOS calls the app's state. Touched only on `looks`.
    private var appState = "active"
    static let launched = Date()
    /// When this build was first started: a model cache is at its coldest then.
    static let installed: Date = {
        let key = "firstStart \(BuildInfo.identity)"
        if let date = UserDefaults.standard.object(forKey: key) as? Date { return date }
        UserDefaults.standard.set(Date(), forKey: key)
        return Date()
    }()
    /// The days whose record was read from the screenshots chosen last.
    private var recordDays: [String] = []
    /// Screenshots with values of the record and no date of their own, until the player says the day.
    private var undated: [(found: [(box: CGRect, text: String)], image: CIImage)] = []
    /// Whether one of the screenshots being read shows an item's stats without its header.
    private var headless = false
    /// Touched only on `queue`: one of the chosen screenshots is of an item in another language than English.
    private var notEnglish = false
    private var language = OtherLanguageTeller()
    /// The war screens among the screenshots being read. They are filed when all are read, so that those before the
    /// first one that names the kingdoms go to its war. Nil during a capture, when each screen is filed as it comes.
    private var warScreens: [War.Screen]?
    private var warTeller = WarTeller()
    private var warVisit = PageVisit()
    /// Touched only on `queue`: when the screen now being read was shown, which a notice of the reading is dated by.
    private var shownAt = Date()
    /// Readings without the War page since it was last seen, and when that was: stops are looked for while there are
    /// fewer than two. A capture starts with none, as it may start on the War page with the lists about to be scrolled.
    private var awayFromWar = 0, warSighted = Date.distantPast
    /// Touched only on `queue`: the number of the newest reading of a war that is read.
    private var lookReading = 0
    /// Touched only on `queue`: a notice of the war that is held while frames wait to be read, and since when.
    private var heldNotice: (since: Date, send: () -> Void)?
    private var scheduled = false
    private var ticks = 0
    private let ciContext = CIContext()

    /// A new capture starts with nothing held, so that the item on screen is announced again. The log goes on.
    func reset() {
        looks.async { [self] in
            (latest, pageSeen, scrolls, warDone, quietPages, recordOver) = (nil, nil, nil, false, [], false)
            (pageLeft, pageProven) = (.distantPast, .distantPast)
            (atWar, raidStartBy) = (true, .distantPast)
            (raidHold, raidLooked, raidLooks, stopLooks) = (RaidHold(), .distantPast, (0, 0), (0, 0))
            (idle, lastFrame) = (0, nil)
            reader.restart()
            timer?.cancel()
            let timer = DispatchSource.makeTimerSource(queue: looks)
            timer.schedule(deadline: .now() + 0.1, repeating: 0.1)
            timer.setEventHandler { [weak self] in self?.look() }
            timer.resume()
            self.timer = timer
            Self.noteStopSettings()
        }
        queue.async { [self] in
            (lastWarStop, heldNotice) = (.distantPast, nil)
            (tracker, waiting, listed) = (Tracker(), nil, nil)
            announcer.restart()
            language = OtherLanguageTeller()
            raids = RaidReader(names: Catalog.bundled.raids)
            (recordEnd, recordTold, ranksTold, warTeller, warVisit) = (false, 0, false, WarTeller(), PageVisit())
            correctedLines = []
            (awayFromWar, warSighted) = (0, .distantPast)
            (recordSeen, recordRead, scrolled, followed, awayFromPage, lastShown, announced, itemAwaited) = (false, false, nil, nil, 0, .distantPast, 0, false)
            (recordDay, recordUnsaved, recordVisit, recordQuiet, recordUntold, recordDone) = (nil, false, PageVisit(), false, false, false)
            recordLook += 1
            lookReading += 1
            (bannerNoted, askewNoted) = (false, false)
            FrameSink.note("capture starting \(Date().formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day().dateSeparator(.dash))), \(BuildInfo.identity)")
            (readingTimes, slowReadings, readings, lastReadingEnded, captureBegan) = (ReadingTimes(), SlowReadings(), 0, nil, Date())
            Self.standstill.withLock { $0.mark() }
            Self.note(TextReading.setup())
            Self.note(TextReading.modelCache())
            Self.noteWithBattery("capture started with")
            readOnceForNothing()
        }
    }

    /// Nothing is on screen to name any more. A frame still waiting to be read is dropped, or it would write the last name back.
    func end(status: String) {
        looks.async { [self] in
            timer?.cancel()
            (timer, latest) = (nil, nil)
            if let lastFrame {
                FrameSink.note("frames: \(Int(delivered)) delivered, the last \(Int(Date().timeIntervalSince(lastFrame))) s before the end, \(Int(idle)) samples without a picture since")
            }
            if raidLooks.count > 0 { FrameSink.note("raid: \(Int(raidLooks.count)) looks for a hold, \(Int(raidLooks.seconds * 1_000_000 / Double(raidLooks.count))) microseconds each") }
            if stopLooks.count > 0 { FrameSink.note("stops: \(Int(stopLooks.count)) looks for a stop, \(Int(stopLooks.seconds * 1_000_000 / Double(stopLooks.count))) microseconds each") }
            if reader.waiting > 0 {
                leftAtEnd = reader.waiting
                FrameSink.note("stops: capture ended with \(Int(reader.waiting)) frames to read")
                holdBackground()
            }
        }
        queue.async { [self] in waiting = nil }
        // After the kept frames that still wait.
        stops.async { [self] in
            queue.sync {
                finishLook()
                finishRecordLook()
                if let open = slowReadings.open(at: Date()) { FrameSink.note("readings still slow at the end, for \(Int(open.seconds)) s, \(Int(open.slow)) slow readings") }
                for line in readingTimes.lines { FrameSink.note(line) }
                readingTimes = ReadingTimes()
                SharedStore.write(name: announcer.chosen ?? "", status: status)
                Self.readItems.flush()
                FrameSink.note("capture ended")
            }
        }
    }

    /// Without the capture the system suspends the app, and the frames that wait would stay unread.
    private func holdBackground() {
        DispatchQueue.main.async { [self] in
            MainActor.assumeIsolated {
                guard background == .invalid else { return }
                FrameSink.note("stops: background time asked for")
                background = UIApplication.shared.beginBackgroundTask { [weak self] in
                    let left = self.map { sink in sink.looks.sync { sink.reader.waiting } } ?? 0
                    FrameSink.note("stops: background time ran out, \(Int(left)) frames not read")
                    self?.releaseBackground()
                }
            }
        }
    }

    private func releaseBackground() {
        DispatchQueue.main.async { [self] in
            MainActor.assumeIsolated {
                guard background != .invalid else { return }
                UIApplication.shared.endBackgroundTask(background)
                background = .invalid
            }
        }
    }

    /// The player's choice from the item list, for the keyboard until the next item is read.
    func choose(_ name: String) {
        queue.async { [self] in
            announcer.choose(name)
            SharedStore.write(name: name, status: "")
            Self.note("item list: a name given to the keyboard")
        }
    }

    func inFront(_ on: Bool) {
        looks.async { [self] in
            front = on
            if on { (latest, pageSeen) = (nil, nil) }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.imageBuffer != nil else { idle += 1; return }
        delivered += 1
        if let lastFrame, Date().timeIntervalSince(lastFrame) >= 10 {
            FrameSink.note("frames: none for \(Int(Date().timeIntervalSince(lastFrame))) s before frame \(Int(delivered)), \(Int(idle)) samples without a picture")
        }
        (lastFrame, idle) = (Date(), 0)
        guard !front else { return }
        (latest, arrived) = (sampleBuffer, Date())
        // Only the newest frame is handed on, so that none pile up behind a reading.
        guard !handed else { return }
        handed = true
        queue.async { [self] in
            let (frame, at, count) = looks.sync {
                handed = false
                return (latest, arrived, delivered)
            }
            frames = count
            if let frame { consider(frame, at: at) }
        }
    }

    /// Ten times a second: has the page stood still long enough to be a stop? A still screen may send no
    /// frames, so the newest one is looked at again.
    private func look() {
        lookForHold()
        // A stop is for the war while its page is on screen, for the record or an adorned item while it is scrolled, and for
        // the raids while one may start: each by its own switch.
        let war = Self.byStops && atWar && Part.kingdom.isOn(), raid = Date() <= raidStartBy && RaidLog.isOn()
        let page = scrolls ?? (war ? .war : nil)
        guard page != nil || raid, let pixels = latest?.imageBuffer else { return }
        let image = CIImage(cvPixelBuffer: pixels)
        reader.detector.hold = UserDefaults.standard.object(forKey: Self.stopHoldKey) as? Double ?? StopDetector().hold
        reader.detector.limit = UserDefaults.standard.object(forKey: Self.stopLimitKey) as? Double ?? StopDetector().limit
        let began = Date()
        let grey = small(image)
        stopLooks = (stopLooks.count + 1, stopLooks.seconds + Date().timeIntervalSince(began))
        switch reader.look(grey, at: ProcessInfo.processInfo.systemUptime) {
        case .nothing: return
        case .passed: return FrameSink.note("stop passed over: \(Int(reader.waiting)) frames wait to be read")
        case .keep: break
        }
        // The first still frame, copied before anything is told, so that the stop's own banner is not in it.
        guard let kept = ciContext.createCGImage(image, from: image.extent) else {
            reader.lose()
            return FrameSink.note("stop dropped: the frame could not be copied")
        }
        FrameSink.note("stop: frame kept, \(Int(reader.waiting)) to read")
        // What the frame shows was on screen now, whenever it is read.
        let seen = Date()
        stopKept = seen
        // The record or an item may have been closed since it was last read: told at once only if the page has been scrolled.
        var fits = page == .war && !warDone && !quietPages.contains(.war)
        if scrolls != nil, let before = reader.detector.before {
            let change = StopDetector.change(from: before, to: grey, width: Self.smallWidth)
            let scrolled = change < StopDetector.scrollLimit
            if !scrolled { pageLeft = seen }
            fits = scrolled && pageProven >= pageLeft
            FrameSink.note("stop: \(scrolled ? "the page is scrolled" : "another page, or scrolled far"), \(Int(min(change, 9.99) * 100)) % differs")
        }
        let told = fits && Self.stopSignalTime == .atOnce && pageSeen.map { $0.page == page && seen.timeIntervalSince($0.at) < StopSignalTime.recent } ?? false
        if told, let page { signalStop(of: page, seen: seen) }
        stops.async { [self] in
            // A raid's started page can be gone in 1.4 s, so the live frames go first while one may follow. A kept stop
            // loses nothing by waiting, but once the capture has ended no live frame can come.
            while queue.sync(execute: { raids.awaitsStart(at: Date()) }), looks.sync(execute: { leftAtEnd == 0 }) { Thread.sleep(forTimeInterval: 0.1) }
            // Read also after a war with nothing left to read: only the reading tells which war the frame is of.
            let read = queue.sync { readStop(CIImage(cgImage: kept), seen: seen) }
            looks.async { [self] in
                pageSeen = read.map { ($0, Date()) }
                // Read late, with a later stop already waiting, it is not told: the player has scrolled on. Nor is a stop
                // kept for a raid alone.
                if let read, read != .war || war, !told, reader.waiting == 1 { signalStop(of: read, seen: seen) }
                stopsOf = read ?? stopsOf
                stopDone(counted: read != nil, seen: seen)
            }
        }
    }

    /// Every new frame, since a hold can be over before the raid's page has been read.
    private func lookForHold() {
        guard let latest, let pixels = latest.imageBuffer, arrived != raidLooked, RaidLog.isOn() else { return }
        let began = Date()
        if raidLooks.count == 0 { FrameSink.note("raid: frames come as \(Self.format(of: pixels))") }
        raidLooked = arrived
        raidHold.look(RaidHold.pixels(of: pixels) ?? drawn(pixels), at: Self.shown(latest) ?? arrived)
        raidLooks = (raidLooks.count + 1, raidLooks.seconds + Date().timeIntervalSince(began))
    }

    /// `RaidHold.area` of a frame in a format that `RaidHold` cannot read itself, such as one of 10 bits.
    private func drawn(_ pixels: CVPixelBuffer) -> [UInt8] {
        let image = CIImage(cvPixelBuffer: pixels), size = image.extent.size, area = RaidHold.area
        // Core Image counts from the foot.
        let part = image.transformed(by: CGAffineTransform(translationX: -area.minX * size.width, y: -(1 - area.maxY) * size.height)
            .concatenating(CGAffineTransform(scaleX: Double(RaidHold.width) / (area.width * size.width), y: Double(RaidHold.height) / (area.height * size.height))))
        var rgba = [UInt8](repeating: 0, count: RaidHold.width * RaidHold.height * 4)
        ciContext.render(part, toBitmap: &rgba, rowBytes: RaidHold.width * 4, bounds: CGRect(x: 0, y: 0, width: RaidHold.width, height: RaidHold.height),
                         format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        return rgba
    }

    /// The pixels' format, the curve of their light, which tells HDR from SDR, and the matrix and primaries of their colours.
    private static func format(of pixels: CVPixelBuffer) -> String {
        let type = CVPixelBufferGetPixelFormatType(pixels)
        let code = String(decoding: [24, 16, 8, 0].map { UInt8(type >> $0 & 255) }, as: UTF8.self)
        return ([code] + [kCVImageBufferTransferFunctionKey, kCVImageBufferYCbCrMatrixKey, kCVImageBufferColorPrimariesKey].map {
            CVBufferCopyAttachment(pixels, $0, nil) as? String ?? "none"
        }).joined(separator: ", ")
    }

    /// One kept frame is read. Runs on `looks`.
    private func stopDone(counted: Bool, seen: Date) {
        let caught = reader.read(counted: counted)
        let left = reader.waiting
        queue.async { [self] in stopsRead(left: left) }
        if reader.waiting == 0 {
            releaseBackground()
            if leftAtEnd > 0 { FrameSink.note("stops: the \(Int(leftAtEnd)) frames left at the end of the capture are done") }
            leftAtEnd = 0
        }
        guard let caught else { return }
        FrameSink.note("reading caught up: \(Int(caught.stops)) stops, \(Int(caught.missed)) passed over")
        // That the war is read, or the item assessed, is the last word on it: a second notice would take its place on the screen.
        let (page, missed) = (stopsOf, caught.missed)
        let done = page == .war ? warDone : page == .record ? recordOver : scrolls != .item
        if missed == 0, done {
            FrameSink.note("no notice of the reading caught up: the \(page == .war ? "war" : page == .record ? "record" : "item") is read")
        } else if quietPages.contains(page) {
            FrameSink.note("no notice of the reading caught up: the \(page == .war ? "war" : "record") had just been read to its end when it was opened")
        } else if missed == 0 {
            notify(String(localized: "All stops are read"), detail: String(localized: "The scanning has caught up."), kind: page.stop, id: "stops-read", due: seen, logged: "that the reading has caught up")
        } else if !done, caught.stops > 0 || pageSeen != nil {
            let detail = switch page {
            case .war: String(localized: "Scroll through the lists again: \(missed) stops were not read.")
            case .record: String(localized: "Scroll through the record again: \(missed) stops were not read.")
            case .item: String(localized: "Scroll through the adornments again: \(missed) stops were not read.")
            }
            notify(String(localized: "Some stops were missed"), detail: detail, kind: page == .war ? .warScrollAgain : page == .record ? .record : .item,
                   id: "stops-read", due: seen, logged: "that \(Int(missed)) stops were missed")
        } else {
            FrameSink.note("no notice of stops passed over: \(!done ? "no page that is scrolled was read" : page == .war ? "the war is read" : page == .record ? "the record is read" : "the item is read")")
        }
    }

    private static let smallWidth = 150
    /// The picture as the stop detector compares it: small, grey, without the top, where banners and the status
    /// bar are, and the foot with its round buttons.
    private func small(_ image: CIImage) -> [UInt8] {
        let (width, height) = (Self.smallWidth, 326)
        let scaled = image.transformed(by: CGAffineTransform(scaleX: Double(width) / image.extent.width, y: Double(height) / image.extent.height),
                                       highQualityDownsample: true)
        // Rows from the top 0.18 to 0.875; Core Image counts from the foot.
        let part = CGRect(x: 0, y: height / 8, width: width, height: 227)
        var grey = [UInt8](repeating: 0, count: width * Int(part.height))
        ciContext.render(scaled, toBitmap: &grey, rowBytes: width, bounds: part, format: .L8, colorSpace: CGColorSpaceCreateDeviceGray())
        return grey
    }

    /// Reads the kept frame of a stop, and says which page that is read by stops it shows, if any.
    private func readStop(_ image: CIImage, seen: Date) -> ScrolledPage? {
        let started = Date()
        var found: [(box: CGRect, text: String)] = []
        var took = 0.0
        shownAt = seen
        followed = nil
        let onPage = StopReader.read(seen: seen, lastRead: lastShown, recognise: {
            found = recognise(image, kind: "stop", seen: seen)
            took = Date().timeIntervalSince(started)
            sight(found, seen: seen)
            return found
        }, page: {
            war($0, in: image, seen: seen)
        }, other: {
            // The page is left, or never was: the text is the item reading's, with no second look at the screen.
            lastWarStop = .distantPast
            read(image, from: nil, stop: (found: $0, seen: seen, took: took))
        })
        // Also when a newer frame has been read: the started page may be in this one only.
        if !onPage { timed("raid") { raid(found, at: seen) } }
        finishReading(found, war: onPage)
        if onPage {
            lastWarStop = seen
            if Self.savesScreen {
                diagnose(image, lines: seenLines.map(\.1), ocrSeconds: Date().timeIntervalSince(started), outcome: "stop on the war page")
            }
        }
        return onPage ? .war : followed
    }

    /// Tells the player that a stop is taken and the page can be scrolled on, in the way chosen in the settings.
    private func signalStop(of page: ScrolledPage, seen: Date) {
        // Why is in the log once, from when the page was opened.
        guard !quietPages.contains(page) else { return }
        guard page != .war || !warDone else { return FrameSink.note("stop signal: none, the war is read") }
        guard page != .war || NoticeChoice.war.isOn() else { return FrameSink.note("stop signal: none, war notices are off") }
        switch UserDefaults.standard.string(forKey: Self.stopSignalKey).flatMap(StopSignal.init) ?? .standard {
        case .none:
            FrameSink.note("stop signal: none")
        case .vibration:
            Self.vibrate(Self.stopVibration.times, for: "stop signal", due: seen)
        case let way:
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Picture taken")
            content.body = String(localized: "Scroll on.")
            content.sound = way == .sound ? .default : nil
            let sound = way == .sound
            // The same identifier for every stop: one banner is replaced and none pile up.
            Self.send(content, kind: page.stop, id: "stop", due: seen) { error in
                if let error {
                    FrameSink.note("stop signal: notice \(sound ? "with" : "without") sound refused: \(FrameSink.code(error))")
                } else {
                    FrameSink.note("stop signal: notice \(sound ? "with" : "without") sound accepted")
                }
            }
        }
    }

    /// Marked as readings are done, so that a queue worked through is told from an app that stood still.
    private static let standstill = OSAllocatedUnfairLock(initialState: Standstill())
    private static func due(queued seen: Date) -> Date { standstill.withLock { $0.due(queued: seen) } }

    private static let vibrations = DispatchQueue(label: "goggles.vibrations")
    /// One pattern at a time, with a pause after it, so that a stop's and the war's are never felt as one.
    private static func vibrate(_ times: Int, for what: String, due: Date) {
        vibrations.async {
            if let old = Lateness.tooOld(due: due) { return FrameSink.note("\(what): vibration not asked, \(Int(old)) s old") }
            FrameSink.note("\(what): vibration asked, times: \(Int(times))")
            for at in 0..<times {
                if at > 0 { Thread.sleep(forTimeInterval: 0.4) }
                // Felt over the game while a capture runs, which kSystemSoundID_Vibrate was not; the number is not in
                // Apple's documentation. The call says when it is done, not whether the phone moved.
                AudioServicesPlaySystemSoundWithCompletion(1521) { FrameSink.note("\(what): vibration call returned") }
            }
            Thread.sleep(forTimeInterval: 0.8)
        }
    }

    /// What the phone lets the app's notices do, and the settings of the capture by stops.
    private static func noteStopSettings() {
        FrameSink.note("stops: \(byStops ? "on" : "off"), signal \(UserDefaults.standard.string(forKey: stopSignalKey).flatMap(StopSignal.init) ?? .standard), \(stopSignalTime == .atOnce ? "at once" : "when read"), in a war already read: \(stopSignalInReadWar ? "signalled" : "not signalled")")
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            FrameSink.note("notices: banners \(settings.alertSetting == .enabled ? "allowed" : "off"), sounds \(settings.soundSetting == .enabled ? "allowed" : "off")")
        }
    }

    /// What the app has sent, kept between runs: a picture chosen later can show a notice of an earlier one.
    private static let ownNotices = OSAllocatedUnfairLock(initialState: UserDefaults.standard.data(forKey: ownNoticesKey)
        .flatMap { try? JSONDecoder().decode(OwnNotices.self, from: $0) } ?? OwnNotices())
    private static let ownNoticesKey = "ownNotices"

    /// Reads pictures the player chose, with nothing held from before, and returns the names it gave.
    func read(screenshots: [CIImage]) async -> (names: [String], days: [String], undated: Int, pairs: Int, headless: Bool, notEnglish: Bool) {
        await withCheckedContinuation { done in
            queue.async { [self] in
                (tracker, waiting, listed) = (Tracker(), nil, nil)
                announcer.restart()
                (recordEnd, recordTold, ranksTold, bannerNoted, askewNoted) = (false, 0, false, false, false)
                (recordDays, undated) = ([], [])
                warScreens = []
                (headless, notEnglish) = (false, false)
                let names: [String] = screenshots.compactMap { image in
                    // A screenshot says when it was taken, and its record belongs to that day.
                    let taken = (image.properties["{Exif}"] as? [String: Any])?["DateTimeOriginal"] as? String
                    return read(image, from: nil, day: RankLog.day(exif: taken))
                }
                // Asked only when one of them is evidently of the record; others only look like it.
                let log = RankStore.load()
                if !undated.contains(where: { log.holds(Self.screen($0.found, in: $0.image), events: Catalog.bundled.events) }) { undated = [] }
                let pairs = file(War.filingOrder(warScreens ?? [])).pairs
                warScreens = nil
                done.resume(returning: (names, recordDays, undated.count, pairs, headless, notEnglish))
            }
        }
    }

    /// The record of the waiting screenshots under the day the player gave, or dropped without one.
    func finishUndated(day: String?) async -> (days: [String], notSaved: Int) {
        await withCheckedContinuation { done in
            queue.async { [self] in
                shownAt = Date()
                if let day { for picture in undated { record(picture.found, in: picture.image, day: day, live: false) } }
                let notSaved = day == nil ? undated.count : 0
                undated = []
                done.resume(returning: (recordDays, notSaved))
            }
        }
    }

    private static func screen(_ found: [(box: CGRect, text: String)], in image: CIImage? = nil) -> PlayerScreen {
        PlayerScreen(rows: found.map { (left: $0.box.minX, right: $0.box.maxX, y: 1 - $0.box.midY, text: $0.text) },
                     screens: image.map { War.screens(width: Int($0.extent.width), height: Int($0.extent.height)) } ?? 1)
    }

    /// Reads the frame if it is time, and otherwise keeps it until it is. The system sends no frames while
    /// the screen stands still, so a frame that came too early may be the only one of what is now showing.
    private func consider(_ frame: CMSampleBuffer, at arrival: Date) {
        // The fast pace is for an item being scrolled; it ends when that item has not been seen for a while.
        // The player record is a long list scrolled past, and is read at the fast pace too. So is a raid that may be
        // about to start: its started page can be gone in 1.4 s.
        let scrolling = announcer.searching && Date().timeIntervalSince(lastSeen) < 30 || Date().timeIntervalSince(lastRecord) < 10
            || raids.awaitsStart(at: Date())
        let pace: TimeInterval = scrolling ? 0.5 : 2
        // On a page read by stops everything is read in the order it was seen: a frame older than the newest stop shows nothing
        // the stop did not, unless a doubted reading asks for a second look, and a later one waits for the stops. Not while a
        // raid may start: the stops then wait for the live frames.
        if scrolled != nil, arrival < lastShown, !tracker.doubtful, !announcer.doubtful, !language.doubtful { waiting = nil; return }
        let behind = scrolled != nil && !raids.awaitsStart(at: Date()) && looks.sync { reader.waiting } > 0
        // A frame from before the newest stop of the War page shows nothing the stop did not. A later one waits while
        // stops are read, or it would only hold those up, and is not dropped: the page may now stand still. It waits for 10 s
        // from the newest stop kept, and not only from the one last read: read slowly, the stops lag far behind the player.
        if Self.byStops, arrival < lastWarStop { waiting = nil; return }
        let kept = lastWarStop > .distantPast && !raids.awaitsStart(at: Date()) ? looks.sync { reader.waiting > 0 ? stopKept : .distantPast } : .distantPast
        let held = Self.byStops ? max(lastWarStop, kept).addingTimeInterval(10).timeIntervalSinceNow : 0
        let wait = max(pace - Date().timeIntervalSince(lastOCR), held, behind ? 0.5 : 0)
        guard wait > 0 else { read(frame); return }
        waiting = (frame, arrival)
        guard !scheduled else { return }
        scheduled = true
        queue.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self else { return }
            scheduled = false
            if let (frame, at) = waiting { consider(frame, at: at) }
        }
    }

    private func read(_ sampleBuffer: CMSampleBuffer) {
        guard let pixels = sampleBuffer.imageBuffer else { return }
        let began = Date()
        let image = CIImage(cvPixelBuffer: pixels)
        read(image, from: sampleBuffer, imageMs: Int(Date().timeIntervalSince(began) * 1000))
    }

    /// Returns the name given to the item in the picture, when the picture brought a new one.
    @discardableResult
    private func read(_ image: CIImage, from sampleBuffer: CMSampleBuffer?, day: String? = nil,
                      stop: (found: [(box: CGRect, text: String)], seen: Date, took: TimeInterval)? = nil, imageMs: Int = 0) -> String? {
        // A kept stop is older than a frame that waits, which is still to be read.
        if stop == nil { waiting = nil }
        lastOCR = Date()

        let shown = sampleBuffer.flatMap(Self.shown)
        shownAt = stop?.seen ?? shown ?? Date()
        (lastShown, recordSeen) = (shownAt, false)
        // A stop's reading was made before this call, and counts in the time of the pass.
        let started = Date() - (stop?.took ?? 0)
        let found = stop?.found ?? recognise(image, kind: sampleBuffer == nil ? "screenshot" : "live", buffer: sampleBuffer?.imageBuffer,
                                             seen: shown, imageMs: imageMs)
        let read = found.map { (1 - $0.box.midY, $0.text) }
        // A stop's text has been looked at for the war already.
        // Nor is a live frame filed ahead of kept frames of the war, which were seen before it.
        var isWar = false
        if sampleBuffer != nil, stop == nil { sight(found, seen: shownAt) }
        if stop == nil, sampleBuffer == nil || looks.sync(execute: { reader.waiting }) == 0 { isWar = war(found, in: image) }
        if !Part.record.isOn() {
        } else if sampleBuffer != nil || stop != nil {
            timed("record") { record(found, in: image, day: RankLog.day(of: stop?.seen ?? Date()), live: true, seen: stop?.seen ?? Date()) }
        } else if let day {
            record(found, in: image, day: day, live: false)
        } else if Self.screen(found, in: image).stats.isEmpty {
            // Nothing that belongs to a day: at most the banner is kept, as from any picture.
            record(found, in: image, day: "", live: false)
        } else {
            undated.append((found, image))
        }
        let lines = read.map(\.1)
        // Not of a screenshot: a start is two pages after each other in time. A stop's text has been given already.
        if let sampleBuffer { timed("raid") { raid(found, at: Self.shown(sampleBuffer) ?? started) } }
        // Only of a screenshot, which is being read while `warScreens` collects: a capture's frames pass by the header.
        if warScreens == nil || !Part.inventory.isOn() {
        } else if ItemScreen.isHeadless(lines, underNotice: covered != nil) {
            headless = true
            Self.note("item screenshot without its header")
        } else if ItemScreen.isUnread(lines, underNotice: covered != nil) {
            Self.note("item screenshot with a header that did not read as an item's")
        }
        let assesses = Part.inventory.isOn()
        if assesses {
            let other = OtherLanguage.isItem(found)
            if sampleBuffer == nil, stop == nil {
                if other, !notEnglish { Self.note("item screenshot in another language than English") }
                notEnglish = notEnglish || other
            } else if language.tells(other: other, english: lines.contains { $0.hasPrefix("STATS") }, seen: shownAt) {
                notify(OtherLanguage.title, detail: OtherLanguage.detail, kind: .item, id: "language", logged: "that the game is not in English")
            }
        }
        // A stop's record is completed where its war is read.
        let ocrSeconds = Date().timeIntervalSince(started)

        // The last valid item stays when the item screen is no longer visible (rename dialog, keyboard).
        // The item stays held while its screen is scrolled, and the adornment rows that pass are collected.
        var changed: String?
        let band = Adornments.readable(width: image.extent.width, height: image.extent.height)
        let reading = assesses ? Optional(tracker.read(lines: lines, whole: read.filter { band.contains($0.0) }.map(\.1), underNotice: covered != nil)) : nil
        if reading?.scan != nil { lastSeen = Date() }
        if reading?.screen != nil, let cover = ItemScreen.cover(of: lines, underNotice: covered != nil) { Self.note("item read under \(cover)") }
        if let doubt = reading?.rating { Self.note("rating \(doubt.rawValue)") }
        let template = UserDefaults.standard.string(forKey: Self.templateKey) ?? NameTemplate.standard
        let choice = QualityChoice.current()
        // The slot count ends a scroll through the adornments: what is missing is told then, also when the
        // item's quality was known before and there is nothing else new.
        let (awaited, held) = (announcer.outcome == .scroll, tracker.items)
        var notice = reading.flatMap {
            announcer.take($0, items: tracker.items, template: template, quality: choice, still: sampleBuffer == nil && stop == nil)
        }
        if let reading, let scan = reading.scan, let wearing = scan.wearing, reading.slotsRead {
            let compared = WishlistStore.load().heard.adornmentLines(item: scan.item.id, wearing: wearing)
            if !compared.isEmpty {
                Self.note("adornments compared, \(Int(compared.count)) lines, \(Int(wearing.worn.reduce(0) { $0 + $1.count })) named, \(Int(wearing.unread)) unread")
            }
            if !wearing.qualityLines.isEmpty {
                Self.note("adornment qualities told, \(Int(wearing.pieces.reduce(0) { $0 + $1.count })) pieces, \(Int(wearing.pieces.filter { $0.percent != nil }.reduce(0) { $0 + $1.count })) with a per cent")
            }
            if notice == nil, !compared.isEmpty || !wearing.qualityLines.isEmpty { notice = Announcer.Notice(title: announcer.insert, detail: "") }
        }
        if sampleBuffer != nil || stop != nil {
            let ended = reading?.adorned == true && reading?.slotsKnown == true && [.assessed, .celestial].contains(announcer.outcome)
            let awaits = reading?.adorned == true && !ended && [.scroll, .unexplained, .assessed, .celestial].contains(announcer.outcome)
            follow(reading, awaitsSlots: awaits)
            // Felt like a war read, where the item had to be scrolled.
            if awaited || itemAwaited, ended, announced == held, NoticeKind.item.vibrates() {
                Self.vibrate(3, for: "item read", due: Self.due(queued: shownAt))
                // A buzz with no notice says nothing: where no adornment gave a line, the item is told as it is.
                if notice == nil, let scan = reading?.scan {
                    let level = String(scan.screen.level)
                    notice = Announcer.Notice(title: announcer.insert, detail: scan.item.celestial
                        ? String(localized: "Level \(level). Celestial weapons have no quality.")
                        : String(localized: "\(scan.screen.displayName), level \(level)"))
                }
            }
            itemAwaited = awaits
        }
        announced = held
        if let reading, let scan = reading.scan, reading.slotsRead || notice != nil { onScan?(scan) }
        // Where no name was read, the item before is still the one read last.
        // Nor an item that awaits its second reading: the outcome and the name are still those of the item before.
        if !announcer.doubtful, let outcome = announcer.outcome, outcome != .unread, reading?.screen != nil || reading?.scan != nil {
            let item = LastItem(name: announcer.insert, outcome: outcome, read: stop?.seen ?? Date())
            item.save()
            onItem?(item)
            if let reading, let entry = ItemLog.Entry(reading: reading, name: announcer.insert, read: item.read) {
                let current = listed?.held == tracker.items ? listed?.id : nil
                Self.readItems.update { listed = (tracker.items, $0.read(entry, current: current)) }
            }
        }
        if let notice {
            var told = notice
            var logged = announcer.outcome == .unassessable ? "of an item with nothing to assess" : notice.title == Announcer.foreignName.title ? "of an item whose name is not in English" : "of an item that is not in the catalog"
            if let screen = reading?.screen, reading?.scan == nil, screen.random {
                Self.note("randomly generated item, not assessed")
                logged = "of a randomly generated item"
            }
            if let screen = reading?.screen, reading?.scan == nil, let near = Scan.unlisted(screen: screen, adornments: tracker.adornments), let failed = near.failed {
                Self.note("unlisted name not taken for \(near.base.name) without \(near.word): condition \(failed) failed")
            }
            if let scan = reading?.scan {
                if let word = scan.dropped {
                    Self.note("unlisted name taken for \(scan.item.name) without \(word), quality \(Int(scan.result.range.lowerBound)) to \(Int(scan.result.range.upperBound))%")
                }
                changed = notice.title
                let lists = WishlistStore.load().heard
                let low = lists.wants(item: scan.item.id).count
                if low > 0 { Self.note("wishlist notice, \(Int(low)) lists want a stat low") }
                let fitted = lists.marked(notice, item: scan.item.id,
                                          mark: UserDefaults.standard.string(forKey: WishlistStore.markKey) ?? WishlistStore.standardMark,
                                          wearing: scan.wearing, qualities: reading?.slotsRead == true)
                if fitted.listsLeft > 0 { Self.note("notice shortened, \(Int(fitted.listsLeft)) list names left out") }
                if fitted.linesLeft > 0 { Self.note("notice shortened, \(Int(fitted.linesLeft)) lines left to the app") }
                told = fitted.notice
                // A celestial item has no quality; the numbers are its stats read as if it had one.
                let none = !scan.item.celestial && scan.result.range.lowerBound < 0
                if none { Self.note("quality below zero not told, found \(Int(scan.result.range.lowerBound)) to \(Int(scan.result.range.upperBound))%") }
                let quality = scan.item.celestial ? "celestial" : none ? "quality untold" : "quality \(Int(scan.result.range.lowerBound)) to \(Int(scan.result.range.upperBound))%"
                logged = "of \(scan.item.name), \(quality), level \(Int(scan.screen.level))\(lists.matches(item: scan.item.id).isEmpty ? "" : ", on a wishlist")"
            }
            notify(told.title, detail: told.detail, kind: .item, logged: logged)
        }
        // Kept in muted lists too, and also when no notice goes out.
        if let reading, let scan = reading.scan, notice != nil || reading.slotsRead {
            let day = RankLog.day(of: Date())
            let range = scan.result.exact && !scan.item.celestial ? scan.result.range : nil
            let sighting = Sighting(day: day, quality: range, stats: scan.screen.stats, level: scan.screen.levelCertain ? scan.screen.level : nil,
                                    name: NameTemplate.render(template, scan: scan, quality: choice), wearing: reading.slotsRead ? scan.wearing : nil)
            var (kept, counted) = (0, false)
            WishlistStore.update { lists in
                func seen() -> Int { lists.reduce(0) { $0 + ($1.scans?[scan.item.id]?.seen ?? 0) } }
                let before = seen()
                kept = lists.keep(sighting, of: scan.item.id)
                counted = seen() > before
            }
            if counted { Self.note("wishlist: a copy counted as seen") }
            if kept > 0 { Self.note("wishlist: scan kept on \(Int(kept)) lists, \(range == nil ? "without" : "with") a quality") }
        }
        if let separator = reading?.separator { Self.note("thousands separator '\(separator)' in '\(tracker.held?.displayName ?? "")'") }
        if Self.savesScreen {
            let held = tracker.held.map { "\($0.displayName), \(tracker.adornments.kinds.count) kinds of adornment, slots \(tracker.adornments.used.map(String.init) ?? "unread")" }
            // "~" marks a line outside the band that adornment rows are read from, so that a log can be replayed.
            timed("screen text") {
                diagnose(image, lines: seenLines.map { band.contains($0.0) ? $0.1 : "~" + $0.1 }, ocrSeconds: ocrSeconds,
                         outcome: "name '\(announcer.name)', holding \(held ?? "nothing")\(changed == nil ? "" : ", notified")\(reading?.scan?.ratingAgrees.map { $0 ? ", rating agrees" : ", RATING DISAGREES" } ?? "")")
            }
        }
        if assesses, announcer.outcome != barOutcome {
            barOutcome = announcer.outcome
            if let barOutcome { Self.note("keyboard is given the outcome \(barOutcome.rawValue)") }
        }
        let time = Date().formatted(date: .omitted, time: .standard)
        SharedStore.write(
            name: assesses ? announcer.offered : announcer.chosen ?? "",
            status: (assesses && announcer.chosen == nil ? announcer.outcome?.rawValue ?? "" : "") + ", frame \(frames) at \(time), \(lines.count) text lines"
        )
        onUpdate?(frames, changed, lines.prefix(8).joined(separator: " | "))
        // A still screen sends no second frame, so a doubted reading is looked at again, or the item before it would keep its name.
        // Before another frame is taken up, which begins a record of its own.
        finishReading(found, war: isWar)
        if assesses, tracker.doubtful || announcer.doubtful || language.doubtful, waiting == nil, sampleBuffer != nil || stop != nil, let (frame, at) = looks.sync(execute: { latest.map { ($0, arrived) } }) { consider(frame, at: at) }
        return changed
    }

    /// Notes whether the reading is of a page whose stops are signalled: the player record until its end is told, or an
    /// item with adornments until Slots is read, also when its quality is known before. One reading of another screen can be a page in
    /// movement, two are another page. Without a stop signal chosen no stops are taken, and the live screen is read.
    private func follow(_ reading: Tracker.Reading?, awaitsSlots awaits: Bool) {
        let onItem = reading?.onPage == true
        // Without the three vibrations its last stop is told like the others.
        let recordOver = recordRead && NoticeKind.record.vibrates()
        let page: ScrolledPage? = onItem ? (awaits ? .item : nil) : recordSeen && !recordOver ? .record : nil
        let here = page.flatMap { $0.stop.isSent() ? $0 : nil }
        awayFromPage = here == nil ? awayFromPage + 1 : 0
        let before = scrolled
        if here != nil || awayFromPage > 1 || onItem || (before == .item ? !awaits : recordOver) { scrolled = here }
        if scrolled != before { Self.note("stops: \(scrolled == .record ? "looked for, the player record is seen" : scrolled == .item ? "looked for, an adorned item is seen" : "not looked for, the page is left or read")") }
        followed = here
        looks.async { [self, scrolled, shownAt] in
            scrolls = scrolled
            if here != nil { pageProven = max(pageProven, shownAt) }
            if let here { pageSeen = (here, Date()) } else if pageSeen?.page != .war { pageSeen = nil }
        }
    }

    /// Counts a kingdom raid that the player starts.
    private func raid(_ found: [(box: CGRect, text: String)], at time: Date) {
        guard RaidLog.isOn() else { return }
        for event in raids.read(found.map(\.text), at: time, hold: looks.sync { raidHold }) {
            Self.note(event.line)
            guard case .started(let start) = event else { continue }
            let raid = RaidLog.Entry(date: start.time, raid: start.raid, cost: start.cost,
                                     duo: UserDefaults.standard.bool(forKey: RaidLog.duoKey), berserk: start.berserk)
            var passed: RaidLog.Passed?
            let log = RaidStore.update { passed = $0.add(raid, calendar: .current) }
            if RaidStore.file.lastReadFailed {
                notify(String(localized: "Raid not saved: \(raid.name)"), detail: KeptKind.raids.locked,
                       kind: .raid, id: "raid", due: Self.due(queued: raid.date), logged: "that a raid was not saved")
                continue
            }
            if let passed { Self.note(RaidLog.passedLine(passed)) }
            let today = log.sum(.day, of: raid.date, calendar: .current).formatted()
            notify(String(localized: "Raid started: \(raid.name)"),
                   detail: raid.duo ? String(localized: "\(raid.share.formatted()) of \(raid.cost.formatted()) orns, Duo. \(today) today.")
                       : String(localized: "\(raid.cost.formatted()) orns. \(today) today."),
                   kind: .raid, id: "raid", raid: raid, due: Self.due(queued: raid.date), logged: "a raid started")
        }
        // Stops are otherwise looked for on the War page only.
        let by = raids.startBy ?? .distantPast
        looks.async { [self] in raidStartBy = by }
    }

    /// From when a frame was on screen, by its own stamp on the host's clock.
    private static func shown(_ frame: CMSampleBuffer) -> Date? {
        let age = CMTimeGetSeconds(CMTimeSubtract(CMClockGetTime(CMClockGetHostTimeClock()), CMSampleBufferGetPresentationTimeStamp(frame)))
        return age.isFinite && age >= 0 && age < 3600 ? Date(timeIntervalSinceNow: -age) : nil
    }

    override init() {
        super.init()
        _ = (Self.launched, Self.installed)
    }

    func app(_ state: String) { looks.async { [self] in appState = state } }

    /// A reading of a picture of two words before the first real one: whether it is the first that stalls.
    private func readOnceForNothing() {
        guard let words = CIFilter(name: "CITextImageGenerator", parameters: ["inputText": "Kingdom War", "inputFontSize": 48])?.outputImage else { return }
        _ = recognise(words.composited(over: CIImage(color: .white).cropped(to: words.extent.insetBy(dx: -20, dy: -20))), kind: "warm-up")
        finishReading([], war: false)
    }

    /// Runs a part of the work on a reading's text and counts its time to it, for the reading's line.
    private func timed<T>(_ name: String, _ work: () -> T) -> T {
        let started = Date()
        defer {
            let seconds = Date().timeIntervalSince(started)
            if let at = parts.firstIndex(where: { $0.name == name }) { parts[at].seconds += seconds } else { parts.append((name, seconds)) }
        }
        return work()
    }

    /// All that the last reading saw, for the diagnostics, and how far down one of the app's own notices reached in it.
    /// Touched only on `queue`, like the readings.
    private var seenLines: [(Double, String)] = []
    private var covered: Double?

    /// Reads the text and begins the record of the reading, which `finishReading` completes.
    private func recognise(_ image: CIImage, kind: String, buffer: CVPixelBuffer? = nil, seen: Date? = nil, imageMs: Int = 0) -> [(box: CGRect, text: String)] {
        var record = ReadingRecord(kind: kind)
        let began = Date()
        func seconds(since: Date) -> Int { Int(began.timeIntervalSince(since)) }
        readings += 1
        record.number = readings
        record.ageMs = seen.map { Int(began.timeIntervalSince($0) * 1000) }
        (record.waiting, record.app) = looks.sync { (reader.waiting, appState) }
        record.sinceReadingMs = lastReadingEnded.map { Int(began.timeIntervalSince($0) * 1000) }
        (record.sinceInstall, record.sinceLaunch, record.sinceCapture) = (seconds(since: Self.installed), seconds(since: Self.launched), seconds(since: captureBegan))
        let result = TextReading.perform(image, buffer: buffer)
        (record.imageMs, record.performMs, record.cpuMs, record.input, record.queue, record.variations)
            = (imageMs, result.performMs, result.cpuMs, result.input, result.queue, result.variations)
        (record.width, record.height) = (Int(image.extent.width), Int(image.extent.height))
        record.error = result.error.map { Self.code($0) }
        record.firstProgressMs = result.firstProgressMs
        parts = []
        (record.availableMB, record.footprintMB) = TextReading.memory()
        (record.thermal, record.lowPower) = (ProcessInfo.processInfo.thermalState.rawValue, ProcessInfo.processInfo.isLowPowerModeEnabled)
        reading = (record, Date())
        // Nobody downstream gets the words of the app's own notice, or what shines through it.
        seenLines = result.found.map { (1 - $0.box.midY, $0.text) }
        covered = Self.ownNotices.withLock { [seenLines] in $0.reach(seenLines.map { (y: $0.0, text: $0.1) }) }
        guard let covered else { return result.found }
        let left = result.found.filter { 1 - $0.box.midY >= covered }
        Self.note("own notice over the screen: \(Int(result.found.count - left.count)) lines left out, down to \(Int(covered * 100))%")
        return left
    }

    /// `war` says whether the text was taken as the War page's.
    private func finishReading(_ found: [(box: CGRect, text: String)], war: Bool) {
        guard let pending = reading else { return }
        var record = pending.record
        reading = nil
        record.afterMs = Int(Date().timeIntervalSince(pending.recognised) * 1000)
        record.parts = parts.map { "\($0.name) \(Int($0.seconds * 1000))" }
        record.screen = war ? "war" : Self.screen(found).headed ? "record" : ItemScreen(lines: found.map(\.text), underNotice: covered != nil) != nil ? "item" : "other"
        lastReadingEnded = Date()
        Self.standstill.withLock { $0.mark() }
        readingTimes.add(record)
        if record.totalMs > 1000 || record.error != nil || record.kind == "warm-up" || UserDefaults.standard.bool(forKey: TextReading.everyKey) {
            Self.note(record.line)
        }
        if record.kind == "stop" || record.kind == "live" {
            let change = slowReadings.take(record, at: Date())
            if change == .slow {
                Self.noteWithBattery("readings slow: vision \(record.performMs) ms, of which the processor worked \(record.cpuMs); \(record.state), queue \(record.queue);")
            } else if case let .back(seconds, slow) = change {
                Self.note("readings back to speed after \(Int(seconds)) s, \(Int(slow)) slow readings; \(record.state), queue \(record.queue)")
            }
        }
        // Where a long one could be a model compiled anew.
        if record.totalMs > 3000 { Self.note(TextReading.modelCache()) }
    }

    /// The game's Kingdom War page: its pairs and their results are added to the war it belongs to. How light
    /// each line is has to be measured, since the page tells the loser of a battle by dimming the name.
    /// The app's own War page has the game's heading too, and a capture sees it while the app is switched to or
    /// from. Its list of saved wars is what the game's page does not have. The Start page sliding over the game's War
    /// page gave its button's text as a kingdom's name, so that button makes a screen the app's own too.
    private static func isOwnWarPage(_ texts: [String]) -> Bool {
        let own = [String(localized: "Kept wars"), String(localized: "Start capture"), String(localized: "Stop capture")]
        return texts.contains { text in own.contains { text.localizedCaseInsensitiveCompare($0) == .orderedSame } }
    }

    /// Writes the line with the battery's level and whether it charges after it: a phone low on power may read slowly.
    private static func noteWithBattery(_ line: String) {
        // The battery is told on the main thread only.
        DispatchQueue.main.async {
            let device = UIDevice.current
            device.isBatteryMonitoringEnabled = true
            let how = switch device.batteryState {
            case .charging: "charging"
            case .full: "full"
            case .unplugged: "not charging"
            default: "state unknown"
            }
            note("\(line) battery \(Int(device.batteryLevel * 100))%, \(how)")
        }
    }

    /// Stops are of use on the War page only, and reading them on other pages holds up the screen as it is now.
    private func watchForStops(_ there: Bool, seen: Date) {
        // A kept frame from before the page was last seen says nothing about where the player is now.
        if there { warSighted = max(warSighted, seen) } else if seen < warSighted { return }
        // From the record or an item straight to the war: its page has no stops left to signal.
        if there { scrolled = nil }
        looks.async { [self] in
            if there { (pageSeen, scrolls) = ((.war, Date()), nil) } else if pageSeen?.page == .war { pageSeen = nil }
        }
        let before = awayFromWar < 2
        awayFromWar = there ? 0 : min(awayFromWar + 1, 2)
        let now = awayFromWar < 2
        guard now != before else { return }
        if !now { awaitWarLeft() }
        guard Self.byStops else { return }
        Self.note("stops: \(now ? "looked for, the war page is seen" : "not looked for, the war page is not on screen")")
        looks.async { [self] in atWar = now }
    }

    /// The War page is left: what the look gave is told if the player does not come straight back.
    private func awaitWarLeft() {
        let reading = lookReading
        queue.asyncAfter(deadline: .now() + Self.warLeft) { [weak self] in
            guard let self, reading == lookReading, looks.sync(execute: { self.reader.waiting }) == 0 else { return }
            finishLook(goesOn: true)
        }
    }

    /// Runs on `queue` after each kept frame, with how many still wait. What the look gave is told when none does, for
    /// they may be of the same look, and so is a notice that was held for them.
    private func stopsRead(left: Int) {
        if left == 0 {
            tellWhole()
            tellRecordRead()
        }
        guard let held = heldNotice, left == 0 || Date().timeIntervalSince(held.since) >= Self.warSettles else { return }
        heldNotice = nil
        held.send()
    }

    /// A look that has seen every pair of a war read before has nothing more to wait for.
    private func tellWhole() {
        if let war = warTeller.seenWhole(WarStore.load()) { finishLook(war, goesOn: true) }
    }

    /// Looks for the War page in a reading of the capture, before anything is filed: its heading says that the
    /// player is there, and they are told at once, also when the frame waits for older kept ones to be filed.
    private func sight(_ found: [(box: CGRect, text: String)], seen: Date) {
        guard Part.kingdom.isOn() else { return }
        let texts = found.map(\.text)
        let headed = !Self.isOwnWarPage(texts) && texts.contains(where: War.isHeading) && texts.contains("VS")
        // Scrolled below the heading, the page is still known by its pairs.
        let paired = !Self.isOwnWarPage(texts) && texts.count(where: { $0 == "VS" }) > 1 && !War.isGauntlet(texts)
        watchForStops(headed || paired, seen: seen)
        guard headed else {
            if paired { warVisit.there(seen: seen) } else if warVisit.away(seen: seen) { Self.note("war: the page is left") }
            return
        }
        // A war that is read asks for nothing, and that it is read is told. Which war this is, is tried on a copy that is not saved.
        let saved = WarStore.load()
        var log = saved
        let rows: [War.Row] = found.map { (x: $0.box.midX, y: 1 - $0.box.midY, light: 1, text: $0.text) }
        log.read(covered.map { War.uncovered(rows, below: $0) } ?? rows, seen: seen)
        if let war = log.wars.last, war.read == seen, war.isRead {
            warVisit.there(seen: seen)
            if let old = saved.wars.first(where: { $0.id == war.id }), old.isRead, let notice = warTeller.already(old, now: seen, quiet: QuietTime.current(), note: { FrameSink.note($0) }) { tell(notice, war: old.id) }
            return
        }
        // Another war than the one last filed may be on screen: its first stops are not to be taken for that one's.
        looks.async { [self] in (warDone, quietPages) = (false, quietPages.subtracting([.war])) }
        if warVisit.begins(seen: seen) { tell(.begun, war: nil) }
    }

    @discardableResult
    private func war(_ found: [(box: CGRect, text: String)], in image: CIImage, seen: Date = Date()) -> Bool {
        let heading = found.contains { War.isHeading($0.text) }
        guard Part.kingdom.isOn(), heading || found.filter({ $0.text == "VS" }).count > 1 && !War.isGauntlet(found.map(\.text)),
              !Self.isOwnWarPage(found.map(\.text)) else { return false }
        let page = timed("render") { grey(image) }
        var rows: [War.Row] = timed("lightness") {
            found.map { (x: $0.box.midX, y: 1 - $0.box.midY, light: War.lightness(of: $0.box, in: page.pixels, width: page.width, height: page.height), text: $0.text) }
        }
        // The frame lines and the tabs, which text recognition does not see.
        rows += timed("marks") { War.marks(rows, in: page.pixels, width: page.width, height: page.height) }
        rows += found.indices.filter { War.isAnchor(found[$0].text) }.map { War.textHeight(found[$0].box.height, of: rows[$0]) }
        if let covered { rows = War.uncovered(rows, below: covered) }
        rows = War.page(rows, width: page.width, height: page.height)
        if warScreens != nil {
            let taken = (image.properties["{Exif}"] as? [String: Any])?["DateTimeOriginal"] as? String
            warScreens?.append((rows, WarLog.moment(exif: taken)))
            return true
        }
        let (pairs, log, before) = timed("store") { file([(rows, Date())], seen: seen) }
        // Other pages have two "VS" too, the Gauntlet's for one: with no pair and no heading this is not the war page.
        guard pairs > 0 || heading else { return false }
        if WarStore.file.lastReadFailed {
            if warVisit.begins(seen: seen) { tell(.begun, war: nil) }
            return true
        }
        // The top of the page may show no pair yet, and the reading has begun all the same.
        guard let entry = log.wars.last else { return true }
        lastRecord = Date()
        let notice = timed("teller") { warTeller.notice(for: entry, end: log.end(of: rows), before: before,
                                                        seen: log.places(on: rows), now: seen, quiet: QuietTime.current(), note: { FrameSink.note($0) }) }
        // That the reading has begun is told once for a visit, by the first reading that shows the page.
        if let notice, notice != .begun || warVisit.begins(seen: seen) {
            // A misread pair can make a war unread for a while, and then it is told as read again.
            let anew = before.first { $0.id == entry.id }?.done != true
            timed("tell") { tell(notice, war: entry.id, vibrates: anew) }
        }
        if entry.isRead || entry.war.unplaced > 0 { awaitLookOver(of: entry.id) }
        if looks.sync(execute: { reader.waiting }) == 0 { tellWhole() }
        // A screen none of whose pairs was taken says nothing of which war is on screen: the newest may be another.
        guard pairs > 0 else { return true }
        // A war read before has been walked through when the look has seen all of it, and that is felt like a war read.
        if warTeller.walkEnds(entry), NoticeKind.warRead.vibrates() { Self.vibrate(3, for: "war read", due: Self.due(queued: seen)) }
        // A stop needs no receipt once there is nothing left to walk through, and in a war read before none at all
        // where the player has chosen so.
        let done = entry.isRead && (!Self.stopSignalInReadWar || warTeller.walkOver(entry))
        let quiet = warTeller.isQuiet(entry.id)
        looks.async { [self] in
            warDone = done
            if quiet { quietPages.insert(.war) } else { quietPages.remove(.war) }
        }
        return true
    }

    private func awaitLookOver(of war: UUID) {
        lookReading += 1
        let reading = lookReading
        queue.asyncAfter(deadline: .now() + Self.lookOver) { [weak self] in
            guard let self, reading == lookReading else { return }
            // Frames that wait to be read may be of the same look.
            if looks.sync(execute: { self.reader.waiting }) > 0 { return awaitLookOver(of: war) }
            finishLook(war)
        }
    }

    /// Tells what the look at the war gave. It is over then, unless it `goesOn`.
    private func finishLook(_ war: UUID? = nil, goesOn: Bool = false) {
        var notice: WarNotice?
        let log = WarStore.update { notice = warTeller.finish(&$0, goesOn: goesOn, note: { FrameSink.note($0) }) }
        if !goesOn { lookReading += 1 }
        guard let notice else { return }
        Self.note(goesOn ? "war: told before the look is over" : "war: a look is over")
        // Due when the look would be over: told sooner it is early, and after a freeze it is old.
        tell(notice, war: war ?? log.wars.last?.id, due: warSighted.addingTimeInterval(Self.lookOver))
    }

    /// `vibrates` when a war that becomes read here has not been so before in this reading of it.
    private func tell(_ notice: WarNotice, war: UUID?, vibrates: Bool = false, due: Date? = nil) {
        // Nothing of a war is saved then, so whatever was to be told is that.
        if WarStore.file.lastReadFailed {
            return notify(String(localized: "Kingdom war not saved"), detail: KeptKind.wars.locked, kind: notice.kind, id: "war", due: due, logged: "that the war is not saved")
        }
        let title, detail, logged: String
        switch notice {
        case let .already(_, closed, removed):
            logged = "that the war is already read, \(closed ? "nothing in it can change" : "it goes on"), \(Int(removed)) pairs removed by the player"
            title = String(localized: "Kingdom war read")
            detail = notice.lookDetail ?? ""
        case let .known(seen, of, open, _, result):
            logged = "that a war read before \(result == nil ? "has nothing new" : "is over"), \(Int(seen)) of \(Int(of)) pairs seen, \(Int(open)) duels without outcome"
            title = seen < of ? result == nil ? String(localized: "Kingdom war seen in part") : String(localized: "Kingdom war updated") : String(localized: "Kingdom war read")
            detail = notice.lookDetail ?? ""
        case let .changed(duels, seen, of, open, _, _):
            logged = "that \(Int(duels)) duels have a new outcome, \(Int(seen)) of \(Int(of)) pairs seen, \(Int(open)) duels without outcome"
            title = String(localized: "Kingdom war updated")
            detail = notice.lookDetail ?? ""
        case .begun:
            logged = "that the reading of the war has begun"
            title = String(localized: "Scanning the kingdom war")
            detail = String(localized: "Scroll on to the end of both Attack and Defense.")
        case .ended(.attack):
            logged = "that Attack is read"
            title = String(localized: "Attack is read")
            detail = String(localized: "Go on with Defense.")
        case .ended(.defence):
            logged = "that Defense is read"
            title = String(localized: "Defense is read")
            detail = String(localized: "Go on with Attack.")
        case .read(let pairs):
            logged = "that the war is read, \(Int(pairs)) pairs in each list"
            title = String(localized: "Kingdom war read")
            detail = String(localized: "\(pairs) pairs in each list.")
        case .short(_, let attack, let defence):
            logged = "to scroll a list again, \(Int(attack)) pairs in Attack and \(Int(defence)) in Defense"
            (title, detail) = notice.scrollAgain!
        case let .unplaced(pairs, _):
            logged = "that \(Int(pairs)) pairs have no list"
            (title, detail) = notice.scrollAgain!
        }
        // A war read before may be read anew, from the notice itself.
        let again = switch notice {
        case .already, .known, .changed: war
        default: UUID?.none
        }
        // What the first screen of the page calls for is told at once.
        let first = switch notice {
        case .begun, .already: true
        default: false
        }
        notify(title, detail: detail, kind: notice.kind, id: "war", readAgain: again, begins: first, vibrates: vibrates && notice.kind.vibrates(), due: due, logged: logged)
    }

    /// The page in grey, a byte a pixel, rendered once for all that is measured on it.
    private func grey(_ image: CIImage) -> (pixels: [UInt8], width: Int, height: Int) {
        let (width, height) = (Int(image.extent.width), Int(image.extent.height))
        var pixels = [UInt8](repeating: 0, count: width * height)
        ciContext.render(image, toBitmap: &pixels, rowBytes: width, bounds: image.extent, format: .L8, colorSpace: CGColorSpaceCreateDeviceGray())
        return (pixels, width, height)
    }

    /// Reads screens of the War page into the log, and says how many pairs they held.
    private func file(_ screens: [War.Screen], seen: Date? = nil) -> (pairs: Int, log: WarLog, before: [WarLog.Entry]) {
        let day = RankLog.day(of: Date())
        var (pairs, changed, before, saved) = (0, false, [WarLog.Entry](), WarLog())
        let log = WarStore.update { log in
            (before, saved) = (log.wars, log)
            for screen in screens {
                // A kept frame is filed by when it was seen, and a chosen screenshot by when it is read.
                if let seen {
                    pairs += log.read(screen.rows, seen: seen, note: { FrameSink.note($0) })
                } else {
                    pairs += log.read(screen.rows, at: Date(), day: day, taken: screen.taken, note: { FrameSink.note($0) })
                }
            }
            changed = log.wars.map(\.war) != before.map(\.war)
        }
        if changed { FrameSink.note("war: \(Int(pairs)) pairs read, saved") }
        // Also when no pair changed: the time of the reading did.
        if log != saved { onWar?(log) }
        return (pairs, log, before)
    }

    /// The game's Player Record screen: what it says is added to the day's measurement, and the banner at its top is kept.
    private func record(_ found: [(box: CGRect, text: String)], in image: CIImage, day: String, live: Bool, seen: Date = Date()) {
        var screen = Self.screen(found, in: image)
        for line in screen.correct(events: Catalog.bundled.events) where correctedLines.insert(line.read).inserted {
            Self.note("record: line read as '\(line.read)' is '\(line.name)'")
        }
        if !screen.unread.isEmpty {
            for label in RankStore.load().unread(screen) { Self.note("no number read for '\(label)'") }
        }
        if !screen.stats.isEmpty {
            let ranks = [RankLog.global, RankLog.regional, RankLog.competitive]
            // To a hundredth of a degree, about a kilometre: enough for a region, and not an address.
            // The place is where the phone is now, which says nothing about where a screenshot was taken.
            let place = (live ? Place.shared.last : nil).map { (($0.latitude * 100).rounded() / 100, ($0.longitude * 100).rounded() / 100) }
            var (changed, news) = (false, [Int]())
            let log = RankStore.update(later: live) { log in
                let before = log.measurements.last { $0.day == day }.map { day in ranks.map(day.number) }
                changed = log.take(screen, day: day, at: seen, latitude: place?.0, longitude: place?.1)
                let after = log.measurements.last { $0.day == day }.map { day in ranks.map(day.number) } ?? []
                if after != before { news = after.compactMap { $0 } }
            }
            let count = log.measurements.last { $0.day == day }?.stats.count ?? 0
            recordSeen = live && log.holds(screen, events: Catalog.bundled.events)
            // A still page gives one reading, which does not end a visit: one that read the record, or is quiet, ends with its look too.
            if recordSeen, recordVisit.begins(seen: seen) || (recordRead || recordQuiet) && recordDay == nil { openRecord(log, seen: seen) }
            if changed {
                if live { recordUnsaved = true } else { FrameSink.note("record: saved, \(Int(count)) values for the day") }
            }
            // Also when nothing changed: the time of the reading did.
            let saves = !RankStore.file.lastReadFailed
            if saves, changed || screen.headed { onRank?(log) }
            // A record that was read earlier today changes nothing, and the player is told all the same:
            // what counts is that the record is in view under one of its headings, not that it is new.
            if changed || screen.headed {
                // Only these count as a day read: other screens have two columns too.
                if !recordDays.contains(day) { recordDays.append(day) }
                lastRecord = Date()
                recordEnd = recordEnd || screen.sections.contains("STATISTICS")
                if live {
                    recordDay = day
                    awaitRecordLookOver()
                }
            }
            // Not with stops passed over, since the player is then asked to scroll through it again.
            if saves, recordSeen, recordEnd, !recordRead, screen.reachesEnd, looks.sync(execute: { reader.missed }) == 0 {
                (recordRead, recordUntold) = (true, true)
                looks.async { [self] in recordOver = true }
                RankStore.update(later: true) { $0.whole = max(seen, $0.whole ?? seen) }
                Self.note("record: read to its last line")
                if !recordQuiet, NoticeKind.record.vibrates() { Self.vibrate(3, for: "record read", due: Self.due(queued: seen)) }
            }
            let today = log.measurements.last { $0.day == day }.map { day in ranks.compactMap(day.number) } ?? []
            if news.count == 3 || !ranksTold && today.count == 3 && ranks.allSatisfy({ screen.stats[$0] != nil }) {
                // The ranks are a third of the way down: the player is told that there is more to read below.
                ranksTold = true
                let (global, regional, competitive) = (String(today[0]), String(today[1]), String(today[2]))
                if news.count == 3 || !recordQuiet {
                    notify(news.count == 3 ? String(localized: "Rank saved") : String(localized: "Rank read, same as earlier today"),
                           detail: recordQuiet ? String(localized: "Global #\(global) · Regional #\(regional) · Competitive #\(competitive).")
                               : String(localized: "Global #\(global) · Regional #\(regional) · Competitive #\(competitive). Keep scrolling to add the rest of the record."), kind: .record, id: "rank",
                           logged: "of the ranks, \(Int(today[0])), \(Int(today[1])) and \(Int(today[2]))")
                }
            }
            if looks.sync(execute: { reader.waiting }) == 0 { tellRecordRead() }
        }
        if live, !recordSeen, recordVisit.away(seen: seen) { Self.note("record: the page is left") }
        switch Banner.place(found.map { (left: $0.box.minX, right: $0.box.maxX, y: 1 - $0.box.midY, text: $0.text) }, width: image.extent.width, height: image.extent.height) {
        case .none: break
        case .askew:
            if !askewNoted { FrameSink.note("record: banner picture not saved, the page is not in its place") }
            askewNoted = true
        case let .at(place):
            // Core Image counts from the foot.
            let banner = CGRect(x: image.extent.minX + place.minX, y: image.extent.maxY - place.maxY, width: place.width, height: place.height)
            if image.extent.contains(banner), let space = CGColorSpace(name: CGColorSpace.sRGB),
               (try? ciContext.writeJPEGRepresentation(of: image.cropped(to: banner), to: RankStore.banner, colorSpace: space)) != nil {
                if !bannerNoted { FrameSink.note("record: banner picture saved") }
                bannerNoted = true
                onBanner?()
            }
        }
    }

    /// A visit to the record begins: a quiet one when it has just been read to its last line.
    private func openRecord(_ log: RankLog, seen: Date) {
        // What an earlier visit did not read to its end goes on in this one.
        if recordRead { (recordEnd, recordRead) = (false, false) }
        let since = log.quietSince(at: seen)
        recordQuiet = since != nil
        looks.async { [self] in
            recordOver = false
            if since != nil { quietPages.insert(.record) } else { quietPages.remove(.record) }
        }
        recordDone = false
        if let since { return Self.note("no notices or stop signals at this visit: the record was read to its last line \(Int(since)) s ago") }
        notify(String(localized: "Scanning the player record"), detail: String(localized: "Scroll on to its last line."), kind: .record, id: "rank",
               logged: "that the reading of the record has begun")
    }

    /// The last line is read, and so is every stop that was kept before it: the record is written and told as saved at once.
    private func tellRecordRead() {
        guard recordUntold, recordDay != nil, !RankStore.file.lastReadFailed else { return }
        let count = saveRecord()
        recordUntold = false
        guard !recordQuiet, !recordDone else { return }
        (recordDone, recordTold) = (true, count)
        tellRecordSaved(values: count)
    }

    private func tellRecordSaved(values count: Int, due: Date? = nil) {
        notify(String(localized: "Player record saved"), detail: String(localized: "\(count) values read today."), kind: .record, id: "rank",
               due: due, logged: "that the record is saved, \(Int(count)) values")
    }

    /// Writes what the look has read so far, and returns how many values the day has.
    private func saveRecord() -> Int {
        RankStore.save()
        let count = RankStore.load().measurements.last { $0.day == recordDay }?.stats.count ?? 0
        if recordUnsaved { FrameSink.note("record: saved, \(Int(count)) values for the day") }
        recordUnsaved = false
        return count
    }

    private func awaitRecordLookOver() {
        recordLook += 1
        let look = recordLook
        queue.asyncAfter(deadline: .now() + Self.lookOver) { [weak self] in
            guard let self, look == recordLook else { return }
            // Frames that wait to be read may be of the same look.
            if looks.sync(execute: { self.reader.waiting }) > 0 { return awaitRecordLookOver() }
            finishRecordLook()
        }
    }

    /// Writes what the look read, and tells once that the record is saved if it came to its last section and not to its last line.
    private func finishRecordLook() {
        recordLook += 1
        guard recordDay != nil else { return RankStore.save() }
        tellRecordRead()
        let count = saveRecord(), due = lastRecord.addingTimeInterval(Self.lookOver)
        if RankStore.file.lastReadFailed {
            notify(String(localized: "Player record not saved"), detail: KeptKind.record.locked, kind: .record, id: "rank",
                   due: due, logged: "that the record is not saved")
        } else if recordEnd, !recordQuiet, !recordDone, count != recordTold {
            recordTold = count
            tellRecordSaved(values: count, due: due)
        }
        (recordDay, recordUnsaved, recordEnd) = (nil, false, false)
    }

    /// The text of each reading, a line per OCR pass in screen.txt, and the five most recent frames as JPEG.
    /// Shared from the Diagnostics page.
    private func diagnose(_ image: CIImage, lines: [String], ocrSeconds: Double, outcome: String) {
        ticks += 1
        let time = Date().formatted(date: .omitted, time: .standard)
        let size = "\(Int(image.extent.width))x\(Int(image.extent.height))"
        let line = "\(time) tick \(ticks) frame \(frames) \(size) ocr \(Int(ocrSeconds * 1000)) ms [\(outcome)]: "
            + lines.joined(separator: " | ") + "\n"
        // Asked again under the lock, so that nothing is written after a removal.
        Self.logLock.lock()
        defer { Self.logLock.unlock() }
        guard Self.savesScreen else { return }
        Self.log(line, to: DiagnosticsLog.screenFile)
        if let space = CGColorSpace(name: CGColorSpace.sRGB) {
            try? ciContext.writeJPEGRepresentation(
                of: image,
                to: Self.folder.appendingPathComponent("frame-\(ticks % 5).jpg"), colorSpace: space)
        }
    }

    private static let logLock = NSLock()
    private static let folder = DiagnosticsLog.folder(in: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0])

    /// Whether there is anything to share.
    static var hasSavedDiagnostics: Bool { !DiagnosticsLog.saved(in: folder).isEmpty }

    /// Copies what diagnostics saved, while no line is being written.
    static func stageDiagnostics(into scratch: URL, also: [URL] = []) throws -> (folder: URL, files: Int) {
        logLock.lock()
        defer { logLock.unlock() }
        return try DiagnosticsLog.stage(from: folder, into: scratch, also: also)
    }

    /// Keeps one of the system's reports, and says how many old ones went; nil when diagnostics are off.
    static func keepReport(_ report: Data) -> Int? {
        logLock.lock()
        defer { logLock.unlock() }
        return DiagnosticsLog.keep(report: report, in: folder, enabled: UserDefaults.standard.bool(forKey: diagnosticsKey))
    }

    /// Writes no line: it would begin the log that was to be removed.
    static func removeDiagnostics() {
        logLock.lock()
        defer { logLock.unlock() }
        DiagnosticsLog.remove(in: folder)
        named = []
    }

    /// Removes the text of the screen and the frames, and leaves the log of what the app did.
    static func removeScreenText() {
        logLock.lock()
        let removed = DiagnosticsLog.removeScreenText(in: folder)
        named.remove(DiagnosticsLog.screenFile)
        logLock.unlock()
        note("save screen text off: \(Int(removed.lines)) lines and \(Int(removed.frames)) frames removed")
    }

    /// A line in the diagnostics log with its time, when diagnostics are on.
    static func note(_ line: String, evenWhenOff: Bool = false) {
        guard evenWhenOff || UserDefaults.standard.bool(forKey: diagnosticsKey) else { return }
        log("\(Date().formatted(date: .omitted, time: .standard)) \(line)\n")
    }

    /// The pages write to the log as well as the frame queue does.
    private static func log(_ line: String) {
        logLock.lock()
        defer { logLock.unlock() }
        log(line, to: DiagnosticsLog.file)
    }

    private static var named: Set<String> = []

    /// Called with the lock held. A run names its build before its first line in a file: an earlier build may have begun it.
    private static func log(_ line: String, to file: String) {
        let head = "\(Date().formatted(date: .numeric, time: .standard)) \(BuildInfo.identity)\n"
        DiagnosticsLog.append(named.contains(file) ? line : head + line, to: folder.appendingPathComponent(file))
        named.insert(file)
    }

    /// An error by its domain and number: a description can carry an address or a name.
    static func code(_ error: Error) -> String { "\((error as NSError).domain) \((error as NSError).code)" }

    private func notify(_ item: String, detail: String, kind: NoticeKind, id: String = "latest-scan", readAgain: UUID? = nil, raid: RaidLog.Entry? = nil, begins: Bool = false, vibrates: Bool = false, due: Date? = nil, logged: String) {
        // The war's and the reading's catching up come of a queue, which takes its time while the player waits.
        let due = id == "war" || id == "stops-read" ? Self.due(queued: due ?? shownAt) : due ?? shownAt
        // The kind of notice in words of the log's own; send() adds the text itself.
        Self.note("notice \(logged)")
        let content = UNMutableNotificationContent()
        content.title = item
        content.body = detail
        if let readAgain {
            content.categoryIdentifier = NoticeActions.category
            content.userInfo = [NoticeActions.warKey: readAgain.uuidString]
        }
        if let raid {
            content.categoryIdentifier = raid.duo ? NoticeActions.raidDuo : NoticeActions.raidAlone
            content.userInfo = [NoticeActions.raidKey: raid.id.uuidString]
        }
        let send = {
            Self.send(content, kind: kind, id: id, due: due) { error in
                if let error { Self.note("notice refused: \(FrameSink.code(error))") }
            }
            // With the notice and not before: while it is held, a frame that waits may show that the war lacks a pair.
            if vibrates { Self.vibrate(3, for: "war read", due: due) }
        }
        // Frames that wait may each call for a notice of the war, and only the last is wanted. The app holds it and not
        // the system: a time trigger of 2 s showed it after 4 to 6 on the phone. Without frames that wait it goes at once.
        guard id == "war" else { return send() }
        // One that is turned off takes no other's place. That the war is read does: what was held before it is out of date.
        if !kind.isSent(), kind != .warRead { return send() }
        let waiting = looks.sync { reader.waiting }
        if let held = heldNotice { Self.note("notice of the war not sent, a newer one took its place after \(Int(Date().timeIntervalSince(held.since) * 1000)) ms") }
        if begins || waiting == 0 {
            heldNotice = nil
            return send()
        }
        Self.note("notice of the war held, \(Int(waiting)) frames wait to be read")
        heldNotice = (heldNotice?.since ?? Date(), send)
    }

    /// Every notice goes to the system here, unless the player has turned its kind off or chosen no stop signal for one about stops, and its words go to the log as they are sent: without them nobody can
    /// say afterwards what the player was told. tools/check_log.py fails a request made anywhere else.
    /// `due` is when what it tells of was seen, or when its wait was over; without one it is never too old. One that
    /// is too old is left out, and `done` is not called.
    static func send(_ content: UNMutableNotificationContent, kind: NoticeKind?, id: String, trigger: UNNotificationTrigger? = nil,
                     due: Date? = nil, done: (@Sendable (Error?) -> Void)? = nil) {
        if let due, let old = Lateness.tooOld(due: due) {
            note("notice not sent, \(Int(old)) s old: [\(id)]")
            return
        }
        // One that is not sent never lies over the screen, so it is not remembered among the app's own.
        if let kind, !kind.isSent() {
            note("notice not sent, turned off: \(kind.rawValue) [\(id)]")
            done?(nil)
            return
        }
        if let kind { content.userInfo[NoticeKind.infoKey] = kind.rawValue }
        let sent = ownNotices.withLock { notices in
            notices.add(title: content.title, body: content.body)
            return notices
        }
        UserDefaults.standard.set(try? JSONEncoder().encode(sent), forKey: ownNoticesKey)
        note("notice sent [\(id)]: \(content.title) | \(content.body.replacingOccurrences(of: "\n", with: " / "))")
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger)) { error in
            // Taken in by the system, which is not to say that a banner was shown.
            if error == nil { note("notice accepted by the system [\(id)]") }
            done?(error)
        }
    }
}
