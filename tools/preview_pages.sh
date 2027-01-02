#!/bin/bash
# Screenshots of the app's pages in the simulator, in both looks: tools/preview_pages.sh [output folder]
# The capture does not build for the simulator, so a stand-in takes its place; everything drawn is the app's own code.
# UI_STYLE=dark sets the simulator dark, which only the system's look follows (default light).
# TEXT_SIZE=extra-extra-extra-large renders with that text size of the phone (see xcrun simctl ui).
# PREVIEW_DEVICE=iPhone-13-mini renders on a narrower phone, 375 points (default iPhone-16-Pro, 402).
# raids-week, -month, -period, -total and -all are the Raids page with all five views on, in that view.
# raids-kept, raids-keptpage, raids-locked, war-kept, record-kept, wishlists-kept and items-kept are the warning about a saved file that cannot be read: a broken file,
# the page behind the row, and a file that cannot be opened. Name them last, since the files stay as they leave them.
# war-unread is the Kingdom War page with a second war, which ended without its result having been read, and war-card its
# shared picture. Name them last too.
# record-EVENTS-values, record-STATISTICS-auto and the like are the Record page with that preset's lines in that scale, from
# the measurements of the app's rank.json that PREVIEW_ARGS="-rankFile /path/rank.json" gives. PREVIEW_APPEARANCE=dark
# draws the simulator in dark, which changes the system's look; it is light otherwise.
# APP_LANGUAGE=sv renders in that language (default en); "en sv" draws both on the one simulator.
# PREVIEW_MAC=375 draws in a window of that width on the Mac, without a simulator, whose first start can take more load
# than the limit below allows. Same code and fonts, but the Mac's drawing of them: no status bar, and always dark.
# PREVIEW_ARGS="-stopSignal vibration -notice-war <false/>" starts the pages with those settings.
# PREVIEW_PROBE=<file.swift> runs that UI test against the app as it starts, in place of the pictures of the pages; see
# tools/intro_probe.sh.
# The pictures are named <look>-<page>.png. Needs xcodegen, timeout (coreutils) and an iOS simulator runtime.
#
# A run leaves the pictures and no simulator: its device, goggles-preview, is shut down and deleted when the run ends,
# also on failure, interrupt and time limit (PREVIEW_LIMIT seconds, 1200). One that a killed run left is removed by
# the next. One run at a time, and none while another simulator is booted.
# It does not start while the 1-minute load is above PREVIEW_LOAD. --wait SECONDS waits up to that long, at most 300,
# for the load to fall before it gives up. Nor does it start while more than PREVIEW_SWAP megabytes of swap (4096) are
# in use: booting a simulator is then more than the machine takes. During the run it stops itself, and says where, when
# the load passes PREVIEW_STOP_LOAD, or, while the simulator boots and settles, PREVIEW_BOOT_LOAD. Each step is printed
# with time and load. Before installing, the run waits for the load to be below PREVIEW_LOAD, at most PREVIEW_SETTLE
# seconds (300). The three load limits are 50 times the number of cores unless set: a minute of high load does no harm,
# and what protects the machine is the lock, the swap limit, the time limit and the removal of the simulator.
# Where the file PREVIEW_HEAVY_LOCK (~/.config/orna-goggles/heavy-lock) can be run, the whole run goes through it,
# as `<lock> --kind capture <command>`, so that it takes its turn with other heavy jobs on the machine.
# A page name ending in -end is the same page scrolled to its foot. PREVIEW_PAGES picks pages, and with
# APP_LANGUAGE set the names end in the language.
# tools/preview_pages.sh --self-test-gates tries the lock, the swap limit and both load limits without a simulator; --self-test
# does that and then boots a device three times, ending each run one of those ways.
set -euo pipefail
for argument; do
    case $argument in
        -h | --help) /usr/bin/sed -n '2,/^[^#]/s/^# \{0,1\}//p' "$0"; exit 0 ;;
        --wait | --self-test | --self-test-gates) ;;
        -*) echo "unknown argument $argument" >&2; /usr/bin/sed -n '2,/^[^#]/s/^# \{0,1\}//p' "$0" >&2; exit 2 ;;
    esac
done
# A folder that may not be written is refused before the lock is waited for.
asked=${1:-}
[ "$asked" != --wait ] || asked=${3:-}
case $asked in --*) ;; *) "$(dirname "$0")/guard_write.sh" "${asked:-$(cd "$(dirname "$0")/.." && pwd)/build/preview}" >/dev/null ;; esac
lock=${PREVIEW_LOCK:-/tmp/goggles-preview.lock} # the test has its own
most=$((50 * $(sysctl -n hw.ncpu))) # the load limits that are not set
load_now() { LC_ALL=C sysctl -n vm.loadavg | awk '{print $2}'; }
above() { LC_ALL=C awk -v a="$1" -v b="$2" 'BEGIN { exit !(a > b) }'; }
swap_now() { LC_ALL=C sysctl -n vm.swapusage | sed -n 's/.*used = \([0-9]*\).*/\1/p'; }
devices() { xcrun simctl list devices | sed -n 's/^ *goggles-preview (\([0-9A-F-]*\)).*/\1/p'; }
if [ "${1:-}" = --self-test-gates ] || [ "${1:-}" = --self-test ]; then
    log=$(mktemp)
    fake=$(mktemp)
    trap 'rm -f "$log" "$fake" "$fake.args"' EXIT
    check() { # name, the status it got, the status it should, a line the log should hold
        if [ "$2" = "$3" ] && grep -q "$4" "$log" && [ ! -e "$fake.lock" ]; then
            echo "ok   $1: exit $2"
        else
            echo "FAIL $1: exit $2, $(cat "$log")" >&2
            exit 1
        fi
    }
    run_gate() { status=0; env PREVIEW_LOCK="$fake.lock" PREVIEW_SWAP=10000000 "$@" bash "$0" >"$log" 2>&1 || status=$?; }
    run_gate PREVIEW_HEAVY_LOCK= PREVIEW_LOAD=100000 PREVIEW_SWAP=-1
    check "swap before the start" $status 1 '^swap in use .* MB is above the limit -1'
    run_gate PREVIEW_HEAVY_LOCK= PREVIEW_LOAD=0
    check "load before the start" $status 1 '^load .* is above the limit 0'
    run_gate PREVIEW_HEAVY_LOCK= PREVIEW_LOAD=100000 PREVIEW_STOP_LOAD=0 PREVIEW_BOOT_LOAD=100000 PREVIEW_STOP_EVERY=1 PREVIEW_HOLD=nosim
    check "load during the run" $status 143 '^stopped: load .* above 0 during hold'
    run_gate PREVIEW_HEAVY_LOCK= PREVIEW_LOAD=100000 PREVIEW_STOP_LOAD=100000 PREVIEW_BOOT_LOAD=0 PREVIEW_STOP_EVERY=1 PREVIEW_HOLD=nosim PREVIEW_HOLD_STEP="booting the simulator"
    check "load during the boot" $status 143 '^stopped: load .* above 0 during booting'
    # shellcheck disable=SC2016 # written into the script as they stand
    printf '#!/bin/sh\necho "$1 $2" >"%s.args"\nshift 2\nexec "$@"\n' "$fake" >"$fake"
    chmod +x "$fake"
    run_gate PREVIEW_HEAVY_LOCK="$fake" PREVIEW_LOAD=0
    check "under the lock" $status 1 '^load .* is above the limit 0'
    grep -qx -- '--kind capture' "$fake.args" || { echo "FAIL lock: called as $(cat "$fake.args")" >&2; exit 1; }
    printf '#!/bin/sh\nexit 75\n' >"$fake"
    run_gate PREVIEW_HEAVY_LOCK="$fake" PREVIEW_LOAD=0
    if [ $status != 75 ] || [ -s "$log" ]; then echo "FAIL lock not had: exit $status, $(cat "$log")" >&2; exit 1; fi
    echo "ok   lock not had: exit 75, nothing run"
    [ "$1" = --self-test ] || exit 0
    export PREVIEW_HEAVY_LOCK=
    set -m # each run in a process group of its own, so that it can be interrupted as from a terminal
    run=""
    # A run has a process group of its own, so a signal to the self-test has to be passed on.
    trap '[ -z "$run" ] || kill -- "-$run" 2>/dev/null || true; rm -f "$log"' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM HUP
    for how in failure limit interrupt; do
        case $how in
        failure) PREVIEW_HOLD=fail bash "$0" >"$log" 2>&1 & ;;
        limit) PREVIEW_HOLD=wait PREVIEW_LIMIT=180 bash "$0" >"$log" 2>&1 & ;;
        interrupt) PREVIEW_HOLD=wait PREVIEW_LIMIT=600 bash "$0" >"$log" 2>&1 & ;;
        esac
        run=$!
        if [ $how = interrupt ]; then
            for _ in $(seq 150); do grep -q '^booted' "$log" && break; sleep 2; done
            kill -INT -- "-$run"
        fi
        status=0
        wait $run || status=$?
        cat "$log"
        if grep -q '^booted' "$log" && [ $status != 0 ] && [ -z "$(devices)" ] && [ ! -e "$lock" ]; then
            echo "ok   $how: exit $status, no device and no lock left"
        else
            echo "FAIL $how: exit $status, devices left: $(devices)" >&2
            exit 1
        fi
    done
    exit 0
fi
heavy=${PREVIEW_HEAVY_LOCK-${XDG_CONFIG_HOME:-$HOME/.config}/orna-goggles/heavy-lock}
if [ -z "${PREVIEW_LOCKED:-}" ] && [ -x "$heavy" ]; then
    PREVIEW_LOCKED=1 exec "$heavy" --kind capture bash "$0" "$@"
fi
wait=0
if [ "${1:-}" = --wait ]; then
    wait=${2:?"--wait needs a number of seconds"}
    shift 2
fi
# A simulator and a build on a loaded machine slow all else to a crawl. Checked once: the run's own build raises it.
if [ -z "${PREVIEW_LIMITED:-}" ]; then
    limit=${PREVIEW_LOAD:-$most}
    swap=$(swap_now) swap_limit=${PREVIEW_SWAP:-4096}
    if above "$swap" "$swap_limit"; then
        echo "swap in use $swap MB is above the limit $swap_limit: not starting" >&2
        exit 1
    fi
    deadline=$((SECONDS + (wait < 300 ? wait : 300)))
    while load=$(load_now); above "$load" "$limit"; do
        if [ $SECONDS -ge $deadline ]; then
            echo "load $load is above the limit $limit: not starting" >&2
            exit 1
        fi
        sleep $((deadline - SECONDS < 15 ? deadline - SECONDS : 15))
    done
fi
[ -n "${PREVIEW_LIMITED:-}" ] || PREVIEW_LIMITED=1 exec timeout --kill-after=180 "${PREVIEW_LIMIT:-1200}" bash "$0" "$@"
root=$(cd "$(dirname "$0")/.." && pwd)
out=${1:-$root/build/preview}
out=$("$root/tools/guard_write.sh" "$out")
remove_devices() {
    devices | while read -r id; do
        xcrun simctl shutdown "$id" 2>/dev/null || true
        xcrun simctl delete "$id" && echo "removed goggles-preview $id"
    done
}
shlock -f "$lock" -p $$ || { echo "another preview run holds $lock" >&2; exit 1; }
work=$(mktemp -d)
step() {
    echo "$1" >"$work/step"
    echo "$(date +%T) load $(load_now): $1"
}
# $PPID is the run's `timeout`, which passes the signal to every process of the run, the build included.
watch() {
    local load stop
    while sleep "${PREVIEW_STOP_EVERY:-5}"; do
        case $(cat "$work/step") in
        *"the simulator"*) stop=${PREVIEW_BOOT_LOAD:-$most} ;;
        *) stop=${PREVIEW_STOP_LOAD:-$most} ;;
        esac
        load=$(load_now)
        if above "$load" "$stop"; then
            echo "stopped: load $load is above $stop during $(cat "$work/step")" >&2
            kill -TERM $PPID
            return
        fi
    done
}
if [ "${PREVIEW_HOLD:-}" = nosim ]; then # the self-test: no simulator at all
    trap 'rm -rf "$work" $lock' EXIT
    trap 'exit 143' TERM
    step "${PREVIEW_HOLD_STEP:-hold}"
    watch &
    sleep 60
    exit 1
fi
# By name, not by the id of this run: a signal can fall between the device being made and its id being kept.
# Holding the lock, every such device is this run's or one left behind.
trap 'trap "" INT TERM HUP; remove_devices; rm -rf "$work" $lock' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP
remove_devices
if xcrun simctl list devices booted | grep -v 'goggles-preview (' | grep '(Booted)' >&2; then
    echo "another simulator is booted: not starting beside it" >&2
    exit 1
fi
boot() {
    runtime=$(xcrun simctl list runtimes | grep -o 'com.apple.CoreSimulator.SimRuntime.iOS[0-9-]*' | tail -1)
    device=$(xcrun simctl create goggles-preview "com.apple.CoreSimulator.SimDeviceType.${PREVIEW_DEVICE:-iPhone-16-Pro}" "$runtime")
    xcrun simctl boot "$device"
    xcrun simctl bootstatus "$device" >/dev/null
}
if [ -n "${PREVIEW_HOLD:-}" ]; then # the self-test: a booted device and no build
    boot
    echo "booted $device"
    [ "$PREVIEW_HOLD" = fail ] || sleep 600
    exit 1
fi
mkdir -p "$out" "$work/Sources"
step "preparing the build"
watch &
watcher=$!
trap 'trap "" INT TERM HUP; kill $watcher 2>/dev/null || true; remove_devices; rm -rf "$work" $lock' EXIT

cp "$root/THIRD-PARTY-NOTICES.md" "$work/Sources/"
cp -R "$root/App/Fonts" "$root/App/Assets.xcassets" "$root"/App/*.xcstrings "$work/Sources/"
# Every page of the app, so that a new file needs no change here. GogglesApp.swift is cut down below.
find "$root/App" -maxdepth 1 -name '*.swift' ! -name GogglesApp.swift ! -name SystemReports.swift -exec cp {} "$work/Sources/" \;
cp "$root"/Shared/*.swift "$root/Keyboard/KeyboardViewController.swift" \
   "$root"/Sources/GogglesCore/{Typing,TouchModel,KeyboardText}.swift "$work/Sources/"
# The Raids page starts in the view, and with the row open, that the launch asks for: no tap reaches a simulator here.
/usr/bin/sed -i '' -e 's/@State var chosen = RaidLog.Pane.day$/@State var chosen = RaidLog.Pane(rawValue: UserDefaults.standard.string(forKey: "pane") ?? "") ?? .day/' \
    -e 's/@State private var showsAll = false$/@State private var showsAll = UserDefaults.standard.bool(forKey: "all")/' \
    -e '/private func kindRows/,$s/let open = isOpen(id, from: false)$/let open = isOpen(id, from: kind.name == UserDefaults.standard.string(forKey: "open"))/' "$work/Sources/Raids.swift"
/usr/bin/sed -i '' 's/{ AllRaidsView() }$/{ if UserDefaults.standard.bool(forKey: "keptPage") { KeptPage(kind: .raids, file: RaidStore.file) } else { AllRaidsView() } }/' "$work/Sources/Raids.swift"
/usr/bin/sed -i '' 's/^private struct KeptPage/struct KeptPage/' "$work/Sources/Kept.swift"
# The app's first page and template page, without the capture that follows them in the file.
sed -e '/^import AudioToolbox$/d' -e '/^import Vision$/d' -e '/ScreenCaptureKit$/d' -e 's/^@main$//' -e 's/read(screenshots: chosen)/read(screenshots: chosen as [Any])/' -e '/^final class Capture:/,$d' "$root/App/GogglesApp.swift" |
    sed '$ { /^@MainActor$/d; }' > "$work/Sources/GogglesApp.swift"
cat > "$work/Sources/Stand.swift" <<'SWIFT'
import GogglesCore
import SwiftUI

@MainActor final class Capture: ObservableObject {
    static let noCatalog = ""
    var status = String(localized: "Idle"), lastItem = "Celestial Lute", notifications = "", notificationsAllowed = true, seen = "Dokkalfar Sword | Att: 329 (+316) Mag: 0"
    var lastScan: Scan? = lute
    var item: LastItem? = LastItem(name: "Balor Helmet", outcome: .scroll, read: Date())
    var isCapturing = false
    var failed = false
    var frames = 42, banners = 0
    @Published var rank = RankStore.update { if UserDefaults.standard.string(forKey: "rankFile") == nil { _ = $0.importCSV("2026-10-01;7000;300;1200\n2026-11-01;5200;210;1100\n2026-12-01;2516;122;1196") } }
    // Invented kingdoms and players: the top of a finished war with three pairs of its Attack list, and two of its Defense list.
    @Published var wars = WarStore.update { log in
        // Where the lines stand on a real page: the kings' duel under the kingdom's name, then a pair for each VS. The first pair needs its levels.
        func read(_ rows: [War.Row], days: Double = 0, day: String) { log.read(rows, at: Date() - days * 86_400, day: day, taken: Date() - days * 86_400) }
        defer {
            // Another war, read yesterday with four hours left: it has ended since, and its result was not read.
            if UserDefaults.standard.bool(forKey: "unread"), log.wars.count == 1 {
                read([
                    (0.24, 0.128, 0.95, "KINGDOM WAR"), (0.8, 0.128, 0.95, "Ends: 4:00:00"), (0.52, 0.222, 1, "VS"), (0.27, 0.245, 1, "NORTHREACH"),
                    (0.75, 0.246, 1, "EASTFALL"), (0.28, 0.584, 1, "Attack"), (0.72, 0.584, 1, "Defense"), (0.22, 0.641, 0.95, "NORTHREACH"),
                    (0.4, 0.672, 0.99, "QUEEN"), (0.4, 0.69, 0.68, "VS"), (0.4, 0.709, 1, "KING"), (0.4, 0.737, 0.84, "REPLAY"),
                    (0.2, 0.714, 0.9, "Alder"), (0.2, 0.731, 0.9, "Level 250 Deity"), (0.7, 0.714, 0.2, "Gorse"), (0.53, 0.81, 0.67, "VS"), (0.28, 0.823, 0.9, "Cedar"), (0.76, 0.817, 0.9, "Hazel"),
                ], days: 1, day: "2026-12-29")
            }
        }
        guard log.wars.isEmpty else { return }
        read([
            (0.24, 0.128, 0.95, "KINGDOM WAR"), (0.52, 0.222, 1, "VS"), (0.27, 0.245, 1, "NORTHREACH"), (0.75, 0.246, 1, "SOUTHMARCH"),
            (0.5, 0.424, 1, "DEFEAT"), (0.28, 0.584, 1, "Attack"), (0.72, 0.584, 1, "Defense"), (0.22, 0.641, 0.95, "NORTHREACH"),
            (0.4, 0.672, 0.99, "QUEEN"), (0.4, 0.69, 0.68, "VS"), (0.4, 0.709, 1, "KING"), (0.4, 0.737, 0.84, "REPLAY"),
            (0.2, 0.714, 0.9, "Alder"), (0.2, 0.731, 0.9, "Level 250 Deity"), (0.7, 0.714, 0.2, "Birch the Tall"), (0.53, 0.81, 0.67, "VS"), (0.28, 0.823, 0.9, "Cedar"), (0.76, 0.817, 0.9, "Dogwood"),
        ], day: "2026-12-27")
        read([
            (0.53, 0.336, 0.66, "VS"), (0.28, 0.35, 0.9, "Cedar"), (0.76, 0.344, 0.9, "Dogwood"),
            (0.56, 0.416, 0.64, "VS"), (0.27, 0.44, 0.2, "Elm"), (0.79, 0.44, 0.9, "Fir"), (0.56, 0.448, 0.85, "REPLAY"),
        ], day: "2026-12-27")
        read([
            (0.28, 0.275, 1, "Attack"), (0.72, 0.275, 1, "Defense"), (0.18, 0.334, 0.94, "SOUTHMARCH"),
            (0.65, 0.363, 0.99, "KING"), (0.66, 0.382, 0.65, "VS"), (0.65, 0.401, 0.99, "QUEEN"), (0.66, 0.429, 0.85, "REPLAY"),
            (0.32, 0.413, 0.9, "Birch the Tall"), (0.84, 0.413, 0.2, "Alder"),
            (0.46, 0.478, 0.67, "VS"), (0.21, 0.51, 0.9, "Dogwood"), (0.75, 0.51, 0.2, "Cedar"), (0.46, 0.509, 0.86, "REPLAY"),
        ], day: "2026-12-27")
    }
    func start() {}
    func stop() {}
    func requestNotifications() async {}
    func inFront(_ on: Bool) {}
    func choose(_ name: String) {}
    func app(_ state: String) {}
    func read(screenshots: [Any]) async {}
    var asksDay = false
    var chosenDay: String?
    func finishScreenshots(day: String?) async {}
}

// A lute as the game shows one, read in two screens: stats and the first piece, then the rest and the slot count.
let lute: Scan? = {
    var tracker = Tracker()
    func read(_ text: String) -> Scan? {
        let lines = text.components(separatedBy: " | ")
        return tracker.read(lines: lines, whole: lines).scan
    }
    _ = read("Celestial Lute | Inventory | Celestial Lute | Celestial Lute of Prometheus | Level 20 | Equipped | STATS | HP: 180 (+180) Att: 1 567 (+1 554) Mag: 1 287 (+608) | Def: 210 (+201) Res: -345 (-354) Dex: 0 (-13) | Ward: 22% (+2) Crit: 32% (+31) | Follower Stats: +7% | ADORNMENTS | Legendary Steady Hands of Prometheus | Att: 65 Res: -129 Crit: 8%")
    return read("Att: 65 Res: -129 Crit: 8% | Legendary Steady Hands of Prometheus | Att: 75 Res: -148 Crit: 8% | Legendary Steady Hands of Selene | Att: 147 Mag: 147 | Att: 69 Res: -137 Crit: 8% | Att: 71 Res: -141 Crit: 8% | DETAILS | Slots 5/5")
}()

@MainActor func scrollToFoot(_ view: UIView) {
    guard let scroll = view as? UIScrollView else { return view.subviews.forEach(scrollToFoot) }
    let foot = scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom - UserDefaults.standard.double(forKey: "up")
    scroll.setContentOffset(CGPoint(x: 0, y: max(-scroll.adjustedContentInset.top, foot)), animated: false)
}

enum FrameSink {
    static let readItems: ItemFile = {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        if UserDefaults.standard.string(forKey: "broken") == "read-items" { try? Data("broken".utf8).write(to: url) }
        return ItemFile(url: url, note: { _ in })
    }()
    static let templateKey = "nameTemplate"
    static let diagnosticsKey = "saveDiagnostics"
    static let screenTextKey = "saveScreenText"
    static let stopsKey = "captureByStops"
    static let stopSignalKey = "stopSignal"
    static let stopSignalTimeKey = "stopSignalTime"
    static let stopVibrationKey = "stopVibration"
    static let stopHoldKey = "stopHold"
    static let stopLimitKey = "stopLimit"
    static func note(_ line: String, evenWhenOff: Bool = false) {}
    static func removeDiagnostics() {}
    static func removeScreenText() {}
    static func send(_ content: Any, kind: Int?, id: String, trigger: Any? = nil) {}
    static var hasSavedDiagnostics: Bool { false }
    static func stageDiagnostics(into scratch: URL, also: [URL] = []) throws -> (folder: URL, files: Int) { (scratch, 0) }
    static func code(_ error: Error) -> String { "\(error)" }
}

// MetricKit's reports need a newer system than the simulator has.
enum SystemReports { static func start() {} }

enum StopSignal: String, CaseIterable { case none, silent, sound, vibration; static let standard = StopSignal.none }
enum StopSignalTime: String { case atOnce, whenRead; static let standard = StopSignalTime.atOnce }
enum StopVibration: String { case once, twice; static let standard = StopVibration.once }

// An outcome that arrives under a sheet, which closes after longer than the notice lives.
struct SheetPage: View {
    let capture: Capture
    @State private var up = true
    var body: some View {
        StartView(capture: capture).sheet(isPresented: $up) { DayQuestion { _ in } }
            .task {
                try? await Task.sleep(for: .seconds(1))
                Notices.shared.show(Notice("Screenshots read", detail: "2"))
                try? await Task.sleep(for: .seconds(6))
                up = false
            }
    }
}

@main struct Preview: App {
    @StateObject private var capture = Capture()
    init() {
        // Every section and block on, so that each is drawn.
        for key in [Part.kingdom.key, RaidLog.key] { UserDefaults.standard.set(true, forKey: key) }
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let raids = documents.appendingPathComponent("raids.json")
        // A player's own measurements, and the lines of the preset asked for.
        if let file = UserDefaults.standard.string(forKey: "rankFile"), let data = FileManager.default.contents(atPath: file),
           let log = try? JSONDecoder().decode(RankLog.self, from: data) {
            try? data.write(to: documents.appendingPathComponent("rank.json"))
            let preset = UserDefaults.standard.string(forKey: "previewPreset")
            let labels = (log.sections ?? [:]).filter { label, heading in heading == preset && log.measurements.contains { $0.number(label) != nil } }.keys.sorted()
            let shown = RankChart.current(labels, in: log.measurements)
            if shown.isEmpty { UserDefaults.standard.removeObject(forKey: "chartLines") } else { UserDefaults.standard.set(shown.joined(separator: "\n"), forKey: "chartLines") }
        }
        // What an earlier launch left as a file that cannot be read.
        if raids.hasDirectoryPath || (try? raids.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { try? FileManager.default.removeItem(at: raids) }
        if let name = UserDefaults.standard.string(forKey: "broken") { try? Data("broken".utf8).write(to: documents.appendingPathComponent(name + ".json")) }
        // A folder where the file should be cannot be read, as a file that iOS protects.
        if UserDefaults.standard.bool(forKey: "locked") {
            try? FileManager.default.removeItem(at: raids)
            try? FileManager.default.createDirectory(at: raids, withIntermediateDirectories: false)
        }
        RaidStore.update { log in
            guard log.entries.isEmpty else { return }
            // Invented: a day of 50 raids and one raid of its own, and three years before it (issue #119).
            let today = Calendar.current.startOfDay(for: .now)
            let kinds = [("DRACON", 650, 18, 1204, 0), ("FOMOR", 650, 12, 877, 0), ("SCRUUG", 1300, 9, 515, 0),
                         ("ARISEN EBON SCRUUG", 5300, 7, 240, 0), ("ARISEN MORRIGAN", 10300, 4, 96, 2)]
            var raids: [RaidLog.Entry] = []
            var ofToday = 0
            for (raid, cost, now, all, duos) in kinds {
                for i in 0..<now { raids.append(.init(date: today.addingTimeInterval(Double(ofToday) * 600), raid: raid, cost: cost, duo: i < duos)); ofToday += 1 }
                for i in 0..<(all - now) { raids.append(.init(date: today.addingTimeInterval(Double(-(i * 1090 / (all - now)) - 1) * 86400 + Double(i % 12) * 3600 + 30000), raid: raid, cost: cost, duo: duos > 0 && i % 3 == 0)) }
            }
            raids.append(.init(date: today.addingTimeInterval(36000), raid: "ARIES", cost: 2300, berserk: true))
            for raid in raids.sorted(by: { $0.date < $1.date }) { _ = log.add(raid, calendar: .current) }
            // The period going on holds some 1500 of them.
            for days in [800, 700, 560] { log.reset(at: today.addingTimeInterval(Double(-days) * 86400 - 1)) }
        }
        // Items read today and on two days before it, with one from the lute's lists.
        FrameSink.readItems.update { log in
            let names = [("Arisen Banshee Robe", "ornate", 192), ("Taranis Hood", "ornate", 187), ("Lyonesse Crown", "superior", 112),
                         ("Fey Banshee Veil", "poor", 88), ("Arisen Fey Plagued Helmet", "ornate", 192), ("Beastfelled Cowl", "broken", 71),
                         ("Serpent Arrows", "", 196), ("Realmspikes", "demonforged", 195), ("Ifrit's Feet", "legendary", 152),
                         ("Heretic's Robe", "ornate", 182), ("Balor Helmet", "famed", 131), ("Dokkalfar Sword", "masterforged", 163)]
            for (i, (name, word, quality)) in names.enumerated().reversed() {
                let read = Date().addingTimeInterval(Double(-i) * (i < 9 ? 240 : 40000))
                log.read(ItemLog.Entry(item: name == "Taranis Hood" ? lute?.item.id : nil, base: name, word: word.isEmpty ? nil : word,
                                       name: "\(quality)% \(name)", read: read,
                                       copy: ScannedCopy(day: RankLog.day(of: read), level: 10, stats: ["hp": 180, "attack": 1567, "magic": 1287, "ward": 22],
                                                         quality: quality...quality, wearing: name == "Taranis Hood" ? lute?.wearing : nil)))
            }
        }
        let file = """
            {"format": 1, "name": "Ember build", "class": "Mage", "purpose": "Raids", "entries": [
                {"slot": "weapon", "item": "ash-wand", "name": "Ash Wand", "rank": 1, "note": "Any element"},
                {"slot": "weapon", "item": "oak-rod", "name": "Oak Rod", "rank": 2},
                {"slot": "head", "item": "moss-hat", "name": "Moss Hat"}]}
            """
        WishlistStore.update { $0.add(Wishlist.read(Data(file.utf8)).map { [$0] } ?? []) }
        WishlistStore.update {
            $0.keep(Sighting(day: "2026-12-01", quality: 188...188), of: "ash-wand")
            $0.keep(Sighting(day: "2026-12-20", quality: 170...171), of: "ash-wand")
            $0.keep(Sighting(day: "2026-12-20"), of: "oak-rod")
        }
        if let item = lute?.item.id {
            let entry = #"{"slot": "weapon", "item": "\#(item)", "name": "Celestial Lute""#
            for file in [
                #"{"format": 1, "name": "Verse build", "entries": [\#(entry), "adornments": [{"name": "Steady Hands of Selene", "count": 2}, {"name": "Crimson Pinion", "count": 8}]}]}"#,
                #"{"format": 1, "name": "Glass build", "statPriority": ["defense:low"], "entries": [\#(entry)}]}"#,
                #"{"format": 1, "name": "Spare build", "entries": [\#(entry)}]}"#,
            ] {
                WishlistStore.update { $0.add(Wishlist.read(Data(file.utf8)).map { [$0] } ?? []) }
            }
        }
    }
    var body: some Scene {
        WindowGroup {
            #if targetEnvironment(macCatalyst)
            Color.clear.task { await draw(PreviewPage(capture: capture)) }
            #else
            PreviewPage(capture: capture)
                .task {
                    guard UserDefaults.standard.string(forKey: "scroll") == "end" else { return }
                    UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).forEach { window in
                        Task { await toFoot(window) }
                    }
                }
            #endif
        }
    }
}

struct PreviewPage: View {
    let capture: Capture
    var body: some View {
        NavigationStack {
            switch UserDefaults.standard.string(forKey: "page") {
            case "wishlists": WishlistsPage()
            // Invented items, one of them in no catalog.
            case "wishlist": WishlistPage(list: WishlistStore.load()[0])
            case "record": RankView(capture: capture)
            case "inventory": InventoryView(capture: capture)
            case "items": AllItemsView(capture: capture)
            case "itemcounts": ItemCountsPage()
            case "item": ItemPage(capture: capture, id: FrameSink.readItems.load().entries.first { $0.base == "Taranis Hood" }?.id ?? UUID())
            case "names": TrackerNamesPage(capture: capture)
            case "day": DayQuestion { _ in }
            case "settings": SettingsView(capture: capture)
            case "about": AboutView()
            case "licences": LicencesView()
            // A row of Licences opened, and the one with copyright lines of its own.
            case "licence", "licence_fonts":
                let typefaces = UserDefaults.standard.string(forKey: "page") == "licence_fonts"
                let notices = (try? String(contentsOf: Bundle.main.url(forResource: "THIRD-PARTY-NOTICES", withExtension: "md")!, encoding: .utf8)) ?? ""
                LicencePage(title: typefaces ? "Typefaces" : "OrnaCodex",
                            uses: typefaces ? "Headings in Cinzel Decorative, other text in Merriweather Sans." : "Assessing items, including base stats.",
                            licence: typefaces ? "SIL Open Font License 1.1" : "MIT licence for the formulas", section: LicenceText.sections(notices)[typefaces ? 1 : 0])
            case "keyboard": KeyboardSettings()
            case "calibration": Calibration()
            case "diagnostics": DiagnosticsPage(capture: capture)
            case "template": TemplatePage(capture: capture)
            case "war": KingdomView(capture: capture)
            case "warcard": if let war = capture.wars.wars.last { WarCard(entry: war).fixedSize().scaleEffect(0.85) }
            case "raids": KingdomView(capture: capture, side: .raids)
            case "notices": NoticeSettings()
            // On the page it is opened from, for the room its title has beside the back button.
                case "stops": NoticeSettings().navigationDestination(isPresented: .constant(true)) { StopSettings() }
            // The notice over a page and over a sheet, to see where it shows.
            case "notice": StartView(capture: capture).onAppear { Notices.shared.show(Notice(String(localized: "Nothing was found in the screenshots."), failed: true)) }
            case "success": StartView(capture: capture).onAppear { Notices.shared.show(Notice(String(localized: "Screenshots read"))) }
            // The answer to a screenshot of an item in another language than English, and its whole text when it is tapped.
            case "language": StartView(capture: capture).onAppear { Notices.shared.show(Notice(OtherLanguage.title, detail: OtherLanguage.detail, failed: true)) }
            case "languageopen": StartView(capture: capture).alert(OtherLanguage.title, isPresented: .constant(true)) { Button("OK") {} } message: {
                Text(verbatim: String(localized: "\(1) of \(1) screenshots could be opened.") + "\n" + OtherLanguage.detail)
            }
            case "sheet": SheetPage(capture: capture)
            // The introduction over Start, as the first launch shows it.
            case "intro": StartView(capture: capture).sheet(isPresented: .constant(true)) { IntroView() }
            default: StartView(capture: capture)
            }
        }
        .modifier(NoticeBar())
        .themed()
    }
}

// Twice: a list learns how long it is as its rows come into view.
@MainActor func toFoot(_ window: UIWindow) async {
    for _ in 0..<2 {
        try? await Task.sleep(for: .seconds(0.5))
        scrollToFoot(window)
    }
}

#if targetEnvironment(macCatalyst)
/// Saves the page, in a window as wide as -width says, in the file -out names, and ends.
@MainActor func draw(_ page: some View) async {
    let defaults = UserDefaults.standard
    guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene, let out = defaults.string(forKey: "out") else { exit(1) }
    let window = UIWindow(windowScene: scene)
    window.frame = CGRect(x: 0, y: 0, width: defaults.double(forKey: "width"), height: 812)
    let host = UIHostingController(rootView: page)
    host.traitOverrides.horizontalSizeClass = .compact
    host.traitOverrides.userInterfaceIdiom = .phone
    window.rootViewController = host
    window.overrideUserInterfaceStyle = .dark
    window.makeKeyAndVisible()
    try? await Task.sleep(for: .seconds(2))
    if defaults.string(forKey: "scroll") == "end" { await toFoot(window) }
    let picture = UIGraphicsImageRenderer(bounds: window.bounds).pngData { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
    do { try picture.write(to: URL(fileURLWithPath: out)) } catch { exit(1) }
    exit(0)
}
#endif
SWIFT
cat > "$work/project.yml" <<YML
name: Preview
options: {deploymentTarget: {iOS: "26.0"}}
packages: {GogglesCore: {path: "$root"}}
targets:
  Preview:
    type: application
    platform: iOS
    sources: [Sources]
    dependencies: [{package: GogglesCore}]
    settings: {base: {PRODUCT_BUNDLE_IDENTIFIER: preview.goggles, SWIFT_VERSION: "5.0", SUPPORTS_MACCATALYST: "YES", DERIVE_MACCATALYST_PRODUCT_BUNDLE_IDENTIFIER: "NO", TARGETED_DEVICE_FAMILY: "1,2", CODE_SIGN_IDENTITY: "-"}}
    info: {path: Info.plist, properties: {UILaunchScreen: {}, CFBundleLocalizations: [en, sv], UIAppFonts: [CinzelDecorative-Bold.ttf, MerriweatherSans.ttf]}}
YML
if [ -n "${PREVIEW_PROBE:-}" ]; then
    # The app's own start in place of the preview's, with its question about notifications.
    /usr/bin/sed -i '' 's/^@main struct Preview/struct Preview/' "$work/Sources/Stand.swift"
    /usr/bin/sed -i '' 's/^struct GogglesApp: App/@main struct GogglesApp: App/' "$work/Sources/GogglesApp.swift"
    /usr/bin/sed -i '' 's/func requestNotifications() async {}$/func requestNotifications() async { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }/' "$work/Sources/Stand.swift"
    /usr/bin/sed -i '' 's/^import SwiftUI$/import SwiftUI; import UserNotifications/' "$work/Sources/Stand.swift"
    mkdir "$work/UITests"
    cp "$PREVIEW_PROBE" "$work/UITests/Probe.swift"
    echo "let probeOut = \"$out\"" >"$work/UITests/Out.swift"
    cat >>"$work/project.yml" <<YML
  UITests:
    type: bundle.ui-testing
    platform: iOS
    sources: [UITests]
    dependencies: [{target: Preview}]
    settings: {base: {GENERATE_INFOPLIST_FILE: YES, SWIFT_VERSION: "5.0", CODE_SIGN_IDENTITY: "-"}}
schemes:
  Preview:
    build: {targets: {Preview: all, UITests: [test]}}
    test: {targets: [UITests]}
YML
fi
(cd "$work" && xcodegen generate >/dev/null)
mkdir -p "$work/home/Documents" "$work/home/Library"
if [ -n "${PREVIEW_PROBE:-}" ]; then
    step "booting the simulator"
    boot
    probe() {
        xcodebuild "$@" -jobs $(($(sysctl -n hw.ncpu) / 2)) -project "$work/Preview.xcodeproj" -scheme Preview \
            -destination "platform=iOS Simulator,id=$device" -derivedDataPath "$work/build" >"$work/probe.log" 2>&1 ||
            { grep -E 'error:|failed|BUILD' "$work/probe.log" | tail -20 >&2; exit 1; }
    }
    step "building"
    probe build-for-testing
    # In this order: a clean installation closed with the button, another one dragged down, the file emptied, and the
    # War page of that installation.
    for name in testButton testDragged testEmptiedFile testNamesHint; do
        step "$name"
        case $name in
        testDragged) xcrun simctl uninstall "$device" preview.goggles ;;
        testEmptiedFile) : >"$(xcrun simctl get_app_container "$device" preview.goggles data)/Documents/intro.json" ;;
        esac
        probe test-without-building "-only-testing:UITests/Probe/$name"
        echo "passed $name"
    done
    step 'done'
    echo "$out"
    exit 0
fi
step "building"
# Half the cores: a build on all of them alone drives the load towards the limit.
destination='generic/platform=iOS Simulator'
[ -z "${PREVIEW_MAC:-}" ] || destination='platform=macOS,variant=Mac Catalyst'
xcodebuild -jobs $(($(sysctl -n hw.ncpu) / 2)) -project "$work/Preview.xcodeproj" -scheme Preview -destination "$destination" -derivedDataPath "$work/build" build 2>&1 |
    grep -E 'error:|BUILD' | tee "$work/build.log"
grep -q 'BUILD SUCCEEDED' "$work/build.log" || { echo "the preview did not build" >&2; exit 1; }

if [ -z "${PREVIEW_MAC:-}" ]; then
step "booting the simulator"
boot
step "waiting for the simulator to settle"
limit=${PREVIEW_LOAD:-$most}
deadline=$((SECONDS + ${PREVIEW_SETTLE:-300}))
while load=$(load_now); above "$load" "$limit"; do
    if [ $SECONDS -ge $deadline ]; then
        echo "load $load is still above the limit $limit after ${PREVIEW_SETTLE:-300} s: not installing" >&2
        exit 1
    fi
    sleep 5
done
[ -z "${PREVIEW_APPEARANCE:-}" ] || xcrun simctl ui "$device" appearance "$PREVIEW_APPEARANCE"
[ -z "${TEXT_SIZE:-}" ] || xcrun simctl ui "$device" content_size "$TEXT_SIZE"
[ -z "${UI_STYLE:-}" ] || xcrun simctl ui "$device" appearance "$UI_STYLE"
step "installing"
xcrun simctl install "$device" "$work/build/Build/Products/Debug-iphonesimulator/Preview.app"
# The first launch on a new simulator can be caught before anything is drawn.
step "first launch"
xcrun simctl launch "$device" preview.goggles >/dev/null
sleep 10
fi
for language in ${APP_LANGUAGE:-en}; do
    for look in game system; do
        for page in ${PREVIEW_PAGES:-start inventory inventory-end wishlists wishlist wishlist-end record war war-end raids raids-end names notice success sheet settings settings-end about about-end licences licence licence_fonts notices notices-end stops keyboard calibration diagnostics template day intro}; do
            scroll=top
            [ "${page%-end}" = "$page" ] || scroll=end
            step "page $language $look $page"
            name=${page%-end}
            extra=()
            case $name in
            raids) extra=(-open "Arisen Morrigan") ;;
            raids-kept) name=raids extra=(-broken raids) ;;
            raids-keptpage) name=raids extra=(-broken raids -all YES -keptPage YES) ;;
            raids-locked) name=raids extra=(-locked YES) ;;
            war-kept) name=war extra=(-broken wars) ;;
            war-unread) name=war extra=(-unread YES) ;;
            war-card) name=warcard extra=(-unread YES) ;;
            items-kept) name=inventory extra=(-broken read-items) ;;
            record-kept) name=record extra=(-broken rank) ;;
            record-*-*)
                preset=${name#record-}
                name=record extra=(-previewPreset "${preset%-*}" -chartScales "${preset%-*}=${preset##*-}") ;;
            wishlists-kept) name=wishlists extra=(-broken wishlists) ;;
            raids-*)
                extra=(-pane "${name#raids-}" -raidView-week YES -raidView-month YES -open "Arisen Morrigan")
                [ "$name" != raids-all ] || extra=(-pane total -all YES)
                name=raids ;;
            settings-raids) name=settings extra=(-part-kingdom NO -part-inventory NO -part-record NO -up 400) ;;
            esac
            shot=$("$root/tools/guard_write.sh" "$out/$look-$page${APP_LANGUAGE:+-$language}.png")
            # Word by word: PREVIEW_ARGS is a list of arguments.
            # shellcheck disable=SC2086
            set -- -page "$name" ${extra[@]+"${extra[@]}"} -scroll $scroll -appearance "$look" -AppleLanguages "($language)" ${PREVIEW_ARGS:-}
            if [ -n "${PREVIEW_MAC:-}" ]; then
                # A home of its own: the app saves in Documents, which on the Mac would be the user's.
                CFFIXED_USER_HOME="$work/home" timeout 30 "$work/build/Build/Products/Debug-maccatalyst/Preview.app/Contents/MacOS/Preview" "$@" -width "$PREVIEW_MAC" -out "$shot" 2>/dev/null
                continue
            fi
            xcrun simctl launch --terminate-running-process "$device" preview.goggles "$@" >/dev/null
            sleep 3
            xcrun simctl io "$device" screenshot "$shot" >/dev/null 2>&1
        done
    done
done
step 'done'
echo "$out"
