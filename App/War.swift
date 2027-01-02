import GogglesCore
import PhotosUI
import SwiftUI

/// The wars read, kept in a file like the player record.
enum WarStore {
    private static let lock = NSLock()
    static let file = KeptFile(FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("wars.json"), empty: WarLog()) { FrameSink.note($0) }

    static func removeOld() { file.removeOld() }

    static func load() -> WarLog { file.load() }

    /// Where the kingdom keeps its wars on the web, as the player has typed it. Empty until then.
    static let trackerKey = "warTracker"

    /// Fetches the page of the kingdom's war tracker and takes in its rosters. Throws when the page cannot
    /// be fetched, and returns nil when it holds no rosters. The app reaches the network for nothing else.
    static func learn(from address: String) async throws -> WarLog? {
        let typed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: typed.contains("://") ? typed : "https://" + typed), url.scheme == "https" else { throw URLError(.badURL) }
        let (data, _) = try await URLSession.shared.data(from: url)
        guard let rosters = WarLog.rosters(inTracker: String(decoding: data, as: UTF8.self)) else { return nil }
        return update { $0.learn(rosters) }
    }

    /// Makes one of the entries that hold the same war, and leaves the file as it was beside it when there were any.
    static func joinDoubles() {
        var log = load()
        let joined = log.joinDoubles()
        guard joined > 0 else { return }
        let old = file.url.deletingLastPathComponent().appendingPathComponent("wars-before-joining.json")
        try? FileManager.default.removeItem(at: old)
        do { try FileManager.default.copyItem(at: file.url, to: old) } catch {
            return FrameSink.note("war: \(Int(joined)) saved wars are in two entries, not joined: no copy could be made")
        }
        update { $0.joinDoubles() }
        FrameSink.note("war: \(Int(joined)) saved wars were in two entries, joined")
    }

    /// Chooses the names of the saved wars anew from what was read of them, by this version's rules.
    static func respell() {
        var changed = 0
        update { changed = $0.respell() }
        if changed > 0 { FrameSink.note("war names: \(Int(changed)) in saved wars chosen anew from their readings") }
    }

    /// Frames are read on one queue and files are imported on another, so a change reads and writes the file in one go.
    @discardableResult
    static func update(_ change: (inout WarLog) -> Void) -> WarLog {
        lock.lock()
        defer { lock.unlock() }
        guard var log = file.read() else { return WarLog() }
        let before = log
        change(&log)
        if log != before { try? file.write(log) }
        for entry in log.wars {
            if let line = entry.war.contradiction, line != before.wars.first(where: { $0.id == entry.id })?.war.contradiction {
                FrameSink.note(line)
            }
        }
        return log
    }
}

/// The kingdom's wars: the pairs of the one chosen with their results, and a picture of them to share.
struct WarView: View {
    @ObservedObject var capture: Capture
    var choice: Binding<KingdomView.Side>?
    @ObservedObject private var actions = NoticeActions.shared
    @State private var chosen: UUID?
    @State private var asksRemoval = false
    /// The list in view, Attack until the player chooses.
    @State private var shown: War.List? = .attack
    @State private var screenshots: [PhotosPickerItem] = []
    /// The name being corrected, as it stands, and what the player has typed for it.
    @State private var correcting: String?
    @State private var spelling = ""
    @AppStorage(WarLog.Entry.Table.csv.key) private var tableAsFile = WarLog.Entry.Table.csv.asFileByDefault
    @AppStorage(WarLog.Entry.Table.markdown.key) private var markdownAsFile = WarLog.Entry.Table.markdown.asFileByDefault
    @AppStorage(NoticeChoice.war.key) private var warNotices = true
    /// Kept on this phone only, like which parts have been seen: it is not a setting of the export.
    @AppStorage("namesHintDismissed") private var namesHintDismissed = false
    @State private var showsNames = false
    @Environment(\.look) private var look

    /// The lists as the game names them, and last the pairs whose list is not known.
    static let lists: [War.List?] = [.attack, .defence, nil]

    static func title(_ list: War.List?) -> String {
        switch list {
        case .attack: "Attack"
        case .defence: "Defense"
        case nil: String(localized: "List not known")
        }
    }

    /// How each list went, a line for each.
    static func lists(_ war: War) -> [String] {
        let score = war.score
        return [String(localized: "Attack \(score.attack.won) won, \(score.attack.lost) lost, \(score.attack.idle) no action"),
                String(localized: "Defense \(score.defence.won) won, \(score.defence.lost) lost, \(score.defence.idle) no action")]
    }

    /// A row with a kingdom's name, which a tap corrects.
    private func kingdom(_ caption: LocalizedStringKey, _ name: String) -> some View {
        Button { correct(name) } label: { LabeledContent(caption, value: name) }
            .bareButton()
            .accessibilityHint("Correct the name")
    }

    private func correct(_ name: String) {
        spelling = name
        correcting = name
    }

    /// The picture of a war as a file to share: shared as a bare picture it has no name, and is saved under a hidden one.
    @MainActor private func picture(_ entry: WarLog.Entry) -> URL {
        // Asked for each time the page is drawn, during a capture too: rendering and writing it anew each time took
        // half the main thread's time on this page (CPU report of 2026-12-28).
        Self.drawn.value(for: Drawn(entry: entry, standing: entry.standing())) {
            let renderer = ImageRenderer(content: WarCard(entry: entry))
            renderer.scale = 3
            let image = renderer.uiImage ?? UIImage()
            let file = Self.shared(entry, ".png")
            try? image.pngData()?.write(to: file, options: .atomic)
            return file
        }
    }
    /// The words for how the war went change when its end has passed, with the entry as it was.
    private struct Drawn: Equatable { var entry: WarLog.Entry, standing: String }
    @MainActor private static var drawn = Last<Drawn, URL>()

    /// A table as a file, or as text where its switch is off: the share sheet then offers Copy, and Save to Files names the text "text" (seen on a phone with iOS 27).
    @ViewBuilder private func shareTable(_ entry: WarLog.Entry, _ table: WarLog.Entry.Table, asFile: Bool, label: LocalizedStringKey) -> some View {
        switch entry.handed(table, asFile: asFile) {
        case let .file(ending, content):
            Button { Self.share(written(content, to: Self.shared(entry, ending)), as: Self.named(table) + ", file") } label: { Text(label).frame(maxWidth: .infinity) }
        case let .text(text):
            Button { Self.share(text, as: Self.named(table) + ", text") } label: { Text(label).frame(maxWidth: .infinity) }
        }
    }

    private static func named(_ table: WarLog.Entry.Table) -> String { table == .csv ? "war table" : "war Markdown table" }

    /// The system's share sheet, shown by hand: `ShareLink` does not say what became of it.
    @MainActor private static func share(_ item: Any, as what: String) {
        FrameSink.note("\(what): share tapped")
        let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
        guard var top = windows.first?.rootViewController else { return FrameSink.note("\(what): no window to share from") }
        while let over = top.presentedViewController { top = over }
        let sheet = UIActivityViewController(activityItems: [item], applicationActivities: nil)
        sheet.completionWithItemsHandler = { activity, done, _, error in
            FrameSink.note("\(what): share \(shareOutcome(activity: activity?.rawValue, done: done))\(error.map { ", failed with \(FrameSink.code($0))" } ?? "")")
        }
        sheet.popoverPresentationController?.sourceView = top.view
        top.present(sheet, animated: true)
    }

    private func written(_ content: String, to file: URL) -> URL {
        try? Data(content.utf8).write(to: file, options: .atomic)
        return file
    }

    /// Where a war's picture or table is written to be shared, under the same name.
    private static func shared(_ entry: WarLog.Entry, _ type: String) -> URL {
        let name = ["War", entry.day, entry.war.theirs ?? ""].joined(separator: " ").filter { $0.isLetter || $0.isNumber || " -".contains($0) }.trimmingCharacters(in: .whitespaces)
        return FileManager.default.temporaryDirectory.appendingPathComponent(name + type)
    }

    private static func label(_ entry: WarLog.Entry) -> String { "\(entry.war.theirs ?? "?") · \(entry.when())" }

    /// Removes a war and says which, and which one the page shows now when that was the one removed.
    private func remove(_ entry: WarLog.Entry, shown: Bool) {
        capture.wars = WarStore.update { $0.remove(entry.id) }
        FrameSink.note(shown ? "war removed, the one shown" : "war removed, one not shown")
        var said = String(localized: "Removed: \(Self.label(entry)).")
        if shown {
            chosen = nil
            said += " " + (capture.wars.wars.last.map { String(localized: "Shown now: \(Self.label($0)).") } ?? String(localized: "No war is kept."))
        }
        Notices.shared.show(Notice(said))
    }

    /// Empties the war and keeps it on the page, so that it is seen to be empty.
    private func reset(_ war: UUID) {
        var pairs = 0
        capture.wars = WarStore.update { pairs = $0.reset(war) }
        chosen = war
        FrameSink.note("war reset, \(Int(pairs)) pairs cleared")
        Notices.shared.show(Notice(String(localized: "The war is emptied."),
                                   detail: String(localized: "Scroll Attack and Defense in the game to read it again.")))
    }

    /// Every war that is kept, the newest first: a tap shows one, a swipe removes it.
    private func kept(shown: UUID) -> some View {
        Section {
            ForEach(capture.wars.wars.reversed()) { war in
                Button {
                    chosen = war.id
                    FrameSink.note("war page: a kept war chosen")
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(verbatim: war.war.theirs ?? "?")
                            Text(verbatim: war.war.lines.isEmpty ? war.when() : "\(war.when()) · \(war.standing())")
                                .lookFont(.footnote).foregroundStyle(.secondary)
                        }
                        .foregroundStyle(.primary)
                        Spacer()
                        if war.id == shown { Image(systemName: "checkmark").accessibilityHidden(true) }
                    }
                }
                .accessibilityAddTraits(war.id == shown ? .isSelected : [])
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button("Remove", role: .destructive) { remove(war, shown: war.id == shown) }
                }
            }
        } header: {
            Heading("Kept wars")
        }
    }

    /// Two buttons of their own: the words lead to Names, the cross puts the hint away for good.
    private var namesHint: some View {
        HStack(spacing: 8) {
            Button {
                FrameSink.note("war page: the hint about names opened")
                showsNames = true
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: "info.circle").foregroundStyle(.tint).accessibilityHidden(true)
                    Text("Names can be misread. If your kingdom has a web page for its wars, the app can fetch the spelling there.")
                        .lookFont(.footnote).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .bareButton()
            Button {
                namesHintDismissed = true
            } label: {
                Image(systemName: "xmark").foregroundStyle(.tint).frame(minWidth: 44, minHeight: 44)
            }
            .bareButton()
            .accessibilityLabel("Dismiss the hint about names")
        }
        .listRowBackground(look == .system ? nil : Look.bar)
    }

    @State private var keptFile = KeptState()

    var body: some View {
        let entry = capture.wars.wars.first { $0.id == chosen } ?? capture.wars.wars.last
        List {
            KeptRow(kind: .wars, file: WarStore.file, state: keptFile)
            KingdomChoice(choice: choice)
            if let entry {
                let lines = entry.war.lines
                // With the war's notices off, the page is where the player learns that a list has to be scrolled again.
                if !warNotices, let again = entry.scrollAgain?.scrollAgain {
                    Section {
                        Label {
                            VStack(alignment: .leading) {
                                Text(verbatim: again.title)
                                Text(verbatim: again.detail).lookFont(.footnote).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        }
                    }
                }
                kept(shown: entry.id)
                Section {
                    if let ours = entry.war.ours { kingdom("Kingdom", ours) }
                    if let theirs = entry.war.theirs { kingdom("Against", theirs) } else { LabeledContent("Against", value: "?") }
                    LabeledContent("Read", value: entry.when())
                    if !lines.isEmpty {
                        LabeledContent("Result", value: entry.standing())
                        ForEach(Self.lists(entry.war), id: \.self) { Text($0) }
                    }
                } header: {
                    Heading("War")
                } footer: {
                    if lines.isEmpty {
                        Text("No pairs of this war are read. Scroll Attack and Defense to their ends in the game.").footerFont()
                    }
                }
                if capture.wars.hintsAtNames(over: entry.war, dismissed: namesHintDismissed) {
                    Section { namesHint }
                }
                if !lines.isEmpty {
                    // One list at a time, as in the game: both under each other is a long page.
                    let lists = Self.lists.filter { list in lines.contains { $0.list == list } }
                    let list = lists.contains(shown) ? shown : lists.first ?? nil
                    Section {
                        if lists.count > 1 {
                            Picker("List", selection: Binding(get: { list }, set: { shown = $0 })) {
                                ForEach(lists, id: \.self) { Text(LocalizedStringKey(Self.title($0))).tag($0) }
                            }
                            .pickerStyle(.segmented)
                        }
                        ForEach(lines.filter { $0.list == list }, id: \.self) { line in
                            WarRow(line: line, correct: correct)
                                .swipeActions(edge: .trailing) {
                                    Button("Remove", role: .destructive) {
                                        capture.wars = WarStore.update { $0.removePair(line, in: entry.id) }
                                        FrameSink.note("war: a pair removed by swipe")
                                    }
                                }
                                .swipeActions(edge: .leading, allowsFullSwipe: false) {
                                    if line.list == nil {
                                        ForEach([War.List.attack, .defence], id: \.self) { to in
                                            Button(LocalizedStringKey(Self.title(to))) {
                                                capture.wars = WarStore.update { $0.movePair(line, to: to, in: entry.id) }
                                                FrameSink.note("war: a pair moved to \(to == .attack ? "Attack" : "Defense")")
                                            }
                                        }
                                    }
                                }
                        }
                    } header: {
                        Heading(LocalizedStringKey(Self.title(list)))
                    }
                    Section {
                        let picture = picture(entry)
                        Button { Self.share(picture, as: "war picture") } label: { Text("Share as a picture").frame(maxWidth: .infinity) }
                            .prominentButton().controlSize(.large).buttonRow(look)
                        shareTable(entry, .csv, asFile: tableAsFile, label: "Share as a CSV")
                            .secondaryButton().controlSize(.large).buttonRow(look)
                        shareTable(entry, .markdown, asFile: markdownAsFile, label: "Share as a Markdown table")
                            .secondaryButton().controlSize(.large).buttonRow(look)
                    } footer: {
                        Text("A pair is read when both names are in view. Open both Attack and Defense in the game and scroll each list to its end. Tap a name that was misread to correct it: the app keeps your spelling and uses it when the name is read again. Swipe a pair left to remove it; swipe a pair without a list right to move it.")
                            .footerFont()
                    }
                }
            } else if !keptFile.locked {
                Text("Nothing read yet. Start a capture and open the War page of your kingdom in the game, or scan screenshots of it. Open both Attack and Defense and scroll each list to its end.")
            }
            Section {
                PhotosPicker(selection: $screenshots, matching: .images) {
                    Text("Scan screenshots").frame(maxWidth: .infinity)
                }
                .secondaryButton().controlSize(.large).buttonRow(look)
                .onChange(of: screenshots) { _, chosen in
                    guard !chosen.isEmpty else { return }
                    FrameSink.note("war page: \(chosen.count) screenshots chosen")
                    Task {
                        await capture.read(screenshots: chosen)
                        screenshots = []
                    }
                }
            } header: {
                Heading("Add")
            }
            Section {
                NavigationLink("Names") { TrackerNamesPage(capture: capture) }
            }
            if let entry {
                Section {
                    // A war that is read is only cleared to be read again; either way what was read of it goes.
                    DestructiveButton(entry.isRead ? "Reset war" : "Remove this war") { asksRemoval = true }
                        .confirmationDialog(entry.isRead ? "Scan this war again from the start?" : "Remove this war?", isPresented: $asksRemoval, titleVisibility: .visible) {
                            Button(entry.isRead ? "Clear" : "Remove", role: .destructive) {
                                if entry.isRead { reset(entry.id) } else { remove(entry, shown: true) }
                            }
                        } message: {
                            Text("Everything read from this war is deleted from this phone.")
                        }
                }
            }
        }
        .onChange(of: actions.readAgain, initial: true) { _, war in
            guard let war else { return }
            actions.readAgain = nil
            // The war may have been cleared since its notice was sent.
            guard capture.wars.wars.contains(where: { $0.id == war }) else { return }
            (chosen, asksRemoval) = (war, true)
        }
        .keptWarning(WarStore.file, $keptFile) { capture.wars = WarStore.load() }
        .themedPage()
        .navigationDestination(isPresented: $showsNames) { TrackerNamesPage(capture: capture) }
        .onChange(of: namesHintDismissed) { FrameSink.note("war page: the hint about names dismissed") }
        // Scrolling the page puts the keyboard away; nothing else on the page does.
        .scrollDismissesKeyboard(.immediately)
        .alert("Correct the name", isPresented: Binding(get: { correcting != nil }, set: { if !$0 { correcting = nil } }), presenting: correcting) { read in
            TextField("Name", text: $spelling).autocorrectionDisabled().textInputAutocapitalization(.never)
            Button("Save") {
                capture.wars = WarStore.update { $0.correct(read, to: spelling) }
                FrameSink.note("war name correction saved")
            }
            Button("Cancel", role: .cancel) {}
        } message: { read in
            Text("Read as \(read). Your spelling is kept, and used when the name is read again.")
        }
    }
}

/// The kingdom's war tracker, where the names are spelt right: typed once and seldom used, so behind a link.
struct TrackerNamesPage: View {
    @ObservedObject var capture: Capture
    @AppStorage(WarStore.trackerKey) private var tracker = ""
    @State private var fetching = false
    @FocusState private var typingAddress: Bool
    @Environment(\.look) private var look

    var body: some View {
        ThemedForm {
            Section {
                TextField("Address of the kingdom's war tracker", text: $tracker)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    .focused($typingAddress)
                    // What is typed gets one line when it is over, not one for each letter.
                    .onChange(of: tracker) { if !typingAddress { FrameSink.note("setting war tracker address changed") } }
                    .noteEdit("setting war tracker address changed", of: tracker, editing: typingAddress)
                Button {
                    fetching = true
                    Task {
                        do {
                            if let log = try await WarStore.learn(from: tracker), !WarStore.file.lastReadFailed {
                                capture.wars = log
                                FrameSink.note("fetch names: \(log.rosters.values.joined().count) names of \(log.rosters.count) kingdoms")
                                Notices.shared.show(Notice(String(localized: "\(log.rosters.values.joined().count) names of \(log.rosters.count) kingdoms are known.")))
                            } else if WarStore.file.lastReadFailed {
                                FrameSink.note("fetch names: not saved, the wars cannot be read")
                                Notices.shared.show(Notice(KeptKind.wars.locked, failed: true))
                            } else {
                                FrameSink.note("fetch names: no names on the page")
                                Notices.shared.show(Notice(String(localized: "No names were found on that page."), failed: true))
                            }
                        } catch {
                            // The domain and code only: the description could name the address.
                            FrameSink.note("fetch names failed: \((error as NSError).domain) \((error as NSError).code)")
                            Notices.shared.show(Notice(String(localized: "The page could not be fetched."), failed: true))
                        }
                        fetching = false
                    }
                } label: {
                    Text("Fetch names").frame(maxWidth: .infinity)
                }
                .secondaryButton().controlSize(.large).buttonRow(look)
                .disabled(fetching || tracker.trimmingCharacters(in: .whitespaces).isEmpty)
            } header: {
                Heading("Names")
            } footer: {
                Text("If your kingdom lists its wars on a web page, the app can take the spelling of the names from it. The app fetches the page only when you tap the button. A name you have corrected stays as you wrote it.")
                    .footerFont()
            }
        }
        .themedTitle("Names")
    }
}

/// One pair: the kingdom's own player, how it went, and the other player. The loser is dimmed, as in the game.
struct WarRow: View {
    let line: War.Line
    /// Called with the name the player tapped, where names can be corrected.
    var correct: ((String) -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            name(line.own, Text(verbatim: line.own).opacity(line.won == false ? 0.45 : 1), .leading)
            Group {
                switch line.won {
                case true: Text("Won").foregroundStyle(.green)
                case false: Text("Lost").foregroundStyle(.red)
                default: Text(line.fought ? "Fought" : "No action").foregroundStyle(.gray)
                }
            }
            .font(.caption.bold())
            name(line.foe, Text(verbatim: line.foe).opacity(line.won == true ? 0.45 : 1), .trailing)
                .multilineTextAlignment(.trailing)
        }
    }

    /// A button where names can be corrected, and only text elsewhere, as on the card that is shared.
    @ViewBuilder private func name(_ name: String, _ text: some View, _ edge: Alignment) -> some View {
        let text = text.frame(maxWidth: .infinity, alignment: edge)
        if let correct {
            Button { correct(name) } label: { text }.bareButton().accessibilityLabel("Correct the name \(name)")
        } else {
            text
        }
    }
}

/// The war as one picture to share: who it was against, how it went, and every pair of both lists.
struct WarCard: View {
    let entry: WarLog.Entry

    var body: some View {
        let lines = entry.war.lines
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: "\(entry.war.ours ?? "?") – \(entry.war.theirs ?? "?")").font(.title3.bold())
            Group {
                Text(verbatim: "\(entry.when()) · \(entry.standing())")
                ForEach(WarView.lists(entry.war), id: \.self) { Text(verbatim: $0) }
            }
            .font(.subheadline).foregroundStyle(.gray)
            ForEach(WarView.lists.filter { list in lines.contains { $0.list == list } }, id: \.self) { list in
                Text(verbatim: WarView.title(list)).font(.headline).padding(.top, 8)
                ForEach(Array(lines.filter { $0.list == list }.enumerated()), id: \.offset) { WarRow(line: $0.element).font(.footnote) }
            }
        }
        .padding(20)
        .frame(width: 440, alignment: .leading)
        .foregroundStyle(.white)
        .background(.black)
    }
}
