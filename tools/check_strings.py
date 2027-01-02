#!/usr/bin/env python3
"""Lists texts that are not translated. Run from anywhere: python3 -I tools/check_strings.py

It prints, and exits 1 when there is any of them:
- "not in catalog": a string literal in App/ or Keyboard/ with no entry in that target's Localizable.xcstrings,
  and a String(localized:) in the shared package with none in the app's. Add the entry, or, for a literal the
  player never reads, add it to NOT_SHOWN below.
- "no Swedish": a catalog entry without a Swedish translation.
- "two names": both words of a pair in TWO_NAMES are used in the Swedish texts.

It reads the source text only, so it does not see that a literal with a catalog entry is used as a plain String,
which shows it untranslated: write String(localized:) wherever the type is String.
"""

import json
import pathlib
import re
import sys

sys.path.append(str(pathlib.Path(__file__).resolve().parent))  # -I leaves the script's directory out
sys.dont_write_bytecode = True
import usage

ROOT = pathlib.Path(__file__).resolve().parent.parent
LANGUAGE = "sv"
# Two words for one thing: the Swedish texts may use the second only.
TWO_NAMES = ((r"s[ck]roll", r"bläddr"), (r"slumpat", r"slumpgenererat"))
# The app also builds the keyboard's view controller, for calibration.
SOURCES = {"App": ["App/*.swift", "Keyboard/*.swift"], "Keyboard": ["Keyboard/*.swift"]}
# Package files whose String(localized:) texts are looked up in the app's catalog.
PACKAGE = "Sources/GogglesCore/*.swift"
# Arguments that name a picture, never a text.
PICTURE = re.compile(r"(systemImage|systemName|symbol):\s*$|Image\($|let image = .*$|shiftImage = $")
# A line for the diagnostics log, in English whatever the language of the app.
LOGGED = re.compile(r"\b(note|noteEdit|noteWithBattery)\(|\blogged(:| \+?=) ")
# Literals that are not read by the player: keys, identifiers, file names, formats, the game's own words.
# fmt: off
NOT_SHOWN = {
    # The file of the item list
    "read-items.json",
    # About: links, the developer's names there, the projects thanked and the file of their licences
    "https://github.com/krissen/goggles-of-minor-insight", "#documentation", "/issues", "/issues/8", "/blob/HEAD/docs/privacy.md", "goggles.gomi.app@gmail.com", "mailto:\\(Self.email)?subject=GoMI", "Discord", "krissen.", "Reddit", "u/krisniem",
    "https://www.reddit.com/user/krisniem", "Bluesky", "@hurlumhei.bsky.social", "https://bsky.app/profile/hurlumhei.bsky.social", "doc.on.doc", "arrow.up.right",
    "YACO (OrnaCodex), 67au", "Orna Fight Tracker, Pokrzywnik", "Cinzel Decorative, Merriweather Sans", "THIRD-PARTY-NOTICES", "md",
    "OrnaCodex (YACO)", "OrnaCodex", "SIL Open Font License 1.1",
    # app: keys, identifiers, file names, formats, log lines, the game's words
    "of Minor Insight", "Goggles of Minor Insight", "-testNotification", "BuildInfo", "CFBundleShortVersionString", "txt", "unknown",
    "version \\(version), build \\(built.trimmingCharacters(in: .whitespacesAndNewlines))",
    "ANGUISH", "Achievements", "CinzelDecorative-Bold", "DateTimeOriginal", "EVENTS", "GUILDS",
    "captureByStops", "stopSignal", "stopSignalTime", "stopVibration", "ownNotices", "wars-before-joining.json", "goggles.vibrations", "stop signal", "war read", "record read", "item read", "stopHold", "stopLimit", "goggles.looks", "goggles.stops", "quietAfterReading", "war-read", "read-again", "stop", "stops-read", "capture-stopped", "language", "STATS",
    "stop on the war page", "eyeglasses", "backpack", "chart.line.uptrend.xyaxis", "shield.lefthalf.filled",
    "exclamationmark.triangle.fill", "checkmark.circle.fill",
    "Icon test", "Leaderboards", "MerriweatherSansRoman-Light", "PLAYER", "Player Record", "RANKINGS", "STATISTICS",
    "The bundled fonts are missing",
    "\\($0.displayName), \\(tracker.adornments.kinds.count) kinds of adornment, slots \\(tracker.adornments.used.map(String.init) ?? \"unread\")",
    "\\(Date().formatted(date: .omitted, time: .standard)) \\(line)\\n",
    "\\(time) tick \\(ticks) frame \\(frames) \\(size) ocr \\(Int(ocrSeconds * 1000)) ms [\\(outcome)]: ", "appearance",
    "auto", "banner.jpg", "calibration-touches.txt", "capture stopped",
    "capture stopped: \\(error.localizedDescription)", "change", "chartLines", "chartRange", "chartScales", "own", "OTHER", "\\(number)\\u{a0}%",
    "en_US_POSIX", ", frame \\(frames) at \\(time), \\(lines.count) text lines", "frame-\\(ticks % 5).jpg",
    "goggles.frames", "icon-test", "latest-scan", "log.txt", "saveScreenText",
    "name '\\(announcer.name)', holding \\(held ?? \"nothing\")\\(changed == nil ? \"\" : \", notified\")\\(reading?.scan?.ratingAgrees.map { $0 ? \", rating agrees\" : \", RATING DISAGREES\" } ?? \"\")",
    "nameTemplate", "goggles_\\(stamp.string(from: Date())).json", "raid", "raid-alone", "raid-duo", "this-raid", "from-now-on", "chevron.left", "chevron.right", "chevron.down", "now", "total", "raids.json", "rank", "rank.json", "saveDiagnostics", "savePlace", "values", "celestial", "quality untold", "quality \\(Int(scan.result.range.lowerBound)) to \\(Int(scan.result.range.upperBound))%", "yyMMdd_HHmmss", "yyyy-MM-dd",
    "{Exif}",
    "wishlistMark", "wishlists.json", "weapon", "off_hand", "head", "torso", "legs", "accessory", ".json",
    "Attack", "DEFEAT", "DRAW", "Defense", "KINGDOM WAR", "START RAID", "VICTORY", "VS", ".png", ".csv", ".md", " -", "https", "https://", "war", "warTracker", "wars.json", "wishlistsChanged", "namesHintDismissed",
    # the trial reading at capture start, and the kinds of reading in the log
    "CITextImageGenerator", "inputText", "inputFontSize", "Kingdom War", "live", "screenshot", "trial",
    # the system's reports and the shared log: words for the log
    "none", "crash", "hang", "processor time", "disk writes", "slow launch", "memory", "another kind", ".keyboard", "keyboard", "app",
    # the battery's state, words for the log
    "charging", "full", "not charging", "state unknown",
    # the reading's record: settings keys and words for the log
    "active", "inactive", "background", "firstStart \\(BuildInfo.identity)", "warm-up", "record", "item", "other",
    "timeEveryReading", "readOnCPU", "readAtUserPriority", "readPixelBuffer", "CIImage", "cpu", "pixel buffer",
    "user priority", "user interactive", "user initiated", "utility", "default", "unspecified", "gpu", "neural engine",
    "another", "not told",
    "render", "lightness", "marks", "store", "teller", "tell", "screen text",
    ", file", ", text", "war table", "war Markdown table", "war picture",
    "text recognition: accurate, revision \\(request.revision), languages \\(languages), language correction \\(request.usesLanguageCorrection ? \"on\" : \"off\"), devices \\(devices)",
    "model cache: not readable", "e5rt", "model cache: \\(url.lastPathComponent), \\((try? files.contentsOfDirectory(atPath: url.path).count) ?? 0) entries", "model cache: none",
    # keyboard log: its place, the words for the bar's kinds and where the keys are
    ' hidden', 'window \\(view.window.map { "\\(type(of: $0))" } ?? "none"), chain \\(chain.joined(separator: " < ")), ', 'layer \\(Int(view.layer.bounds.width))x\\(Int(view.layer.bounds.height)), presentation layer \\(view.layer.presentation() != nil), ', 'in the window at \\(Int(frame.minX)),\\(Int(frame.minY)) \\(Int(frame.width))x\\(Int(frame.height)), ', 'picture of the keys \\(picture.map { "\\(Int($0.width))x\\(Int($0.height))" } ?? "none")',
    "io.github.krissen.goggles.keyboard", ".appex", "keyboard-log.txt", "Library/", "no folder", "\\(Date().formatted(.iso8601)) \\(ProcessInfo.processInfo.processIdentifier) \\(line)\\n", "the log is not written: \\(failure, privacy: .public)", "a name", "random item", "nothing seen",
    "view \\(Int(view.bounds.width))x\\(Int(view.bounds.height)), in a window \\(view.window != nil), hidden \\(view.isHidden), ",
    "keys in the view \\(stack.superview === view), stack \\(Int(stack.frame.width))x\\(Int(stack.frame.height)), keys \\(stack.frames().count)",
    # keyboard: identifiers, key faces, symbol rows and the letters a long press offers
    "ABC", "ßśš", "àáâäæãåā", "çćč", "èéêëēėę", "îïíīįì", "ñń", "ôöòóœøōõ", "ûüùúū", "žźż",
}
# fmt: on


def literals(source):
    """(line, text before on that line, content) of every string literal outside comments."""
    i, line, start = 0, 1, 0
    while i < len(source):
        if source.startswith("//", i):
            end = source.find("\n", i)
            i = len(source) if end < 0 else end
        elif source.startswith('#"', i):
            i = source.index('"#', i + 2) + 2
        elif source[i] == '"':
            end = closing_quote(source, i)
            yield line, source[start:i], source[i + 1 : end]
            i = end + 1
        else:
            if source[i] == "\n":
                line, start = line + 1, i + 1
            i += 1


def closing_quote(source, i):
    i += 1
    while source[i] != '"':
        if source.startswith("\\(", i):
            i = closing_parenthesis(source, i + 1)
        elif source[i] == "\\":
            i += 1
        i += 1
    return i


def closing_parenthesis(source, i):
    depth = 0
    while True:
        if source[i] == '"':
            i = closing_quote(source, i)
        elif source[i] == "(":
            depth += 1
        elif source[i] == ")":
            depth -= 1
            if depth == 0:
                return i
        i += 1


def shape(literal):
    """A literal as the catalog key it becomes, with every value in it as \\0."""
    out, i = "", 0
    while i < len(literal):
        if literal.startswith("\\(", i):
            out, i = out + "\0", closing_parenthesis(literal, i + 1) + 1
        elif literal[i] == "\\":
            out, i = out + {"n": "\n", "t": "\t"}.get(literal[i + 1], literal[i + 1]), i + 2
        else:
            out, i = out + literal[i], i + 1
    return out


def key_shape(key):
    return re.sub(r"%(\d+\$)?(lld|@)", "\0", key)


def translated(node):
    """Whether a localization, with its plural forms and substitutions, has text everywhere."""
    if "stringUnit" in node:
        own = node["stringUnit"].get("state") == "translated" and bool(node["stringUnit"].get("value"))
    else:
        own = "variations" in node
    nested = [form for forms in node.get("variations", {}).values() for form in forms.values()]
    return own and all(translated(n) for n in nested + list(node.get("substitutions", {}).values()))


def values(node):
    if isinstance(node, dict):
        for key, child in node.items():
            yield from [child] if key == "value" else values(child)


def main():
    missing, untranslated = [], []
    for target, patterns in SOURCES.items():
        catalog = ROOT / target / "Localizable.xcstrings"
        strings = json.loads(catalog.read_text(encoding="utf-8"))["strings"]
        known = {key_shape(key) for key in strings}
        files = [(path, False) for pattern in patterns for path in sorted(ROOT.glob(pattern))]
        if target == "App":
            files += [(path, True) for path in sorted(ROOT.glob(PACKAGE))]
        for path, package in files:
            for line, before, text in literals(path.read_text(encoding="utf-8")):
                if package:
                    wanted = before.endswith("String(localized: ")
                else:
                    plain = shape(text).replace("\0", "")
                    wanted = before.endswith("String(localized: ") or (
                        len(plain) > 1
                        and any(c.isalpha() for c in plain)
                        and text not in NOT_SHOWN
                        and not PICTURE.search(before)
                        and not LOGGED.search(before)
                    )
                if wanted and shape(text) not in known:
                    missing.append(f"{path.relative_to(ROOT)}:{line}: not in {target} catalog: {text!r}")
        untranslated += [
            f"{catalog.relative_to(ROOT)}: no Swedish: {key!r}"
            for key, entry in sorted(strings.items())
            if entry.get("shouldTranslate", True) and not translated(entry.get("localizations", {}).get(LANGUAGE, {}))
        ]
    info = ROOT / "App" / "InfoPlist.xcstrings"
    untranslated += [
        f"{info.relative_to(ROOT)}: no Swedish: {key!r}"
        for key, entry in json.loads(info.read_text(encoding="utf-8"))["strings"].items()
        if not translated(entry.get("localizations", {}).get(LANGUAGE, {}))
    ]
    swedish = "\n".join(
        value
        for target in SOURCES
        for entry in json.loads((ROOT / target / "Localizable.xcstrings").read_text(encoding="utf-8"))["strings"].values()
        for value in values(entry.get("localizations", {}).get(LANGUAGE, {}))
    ).lower()
    twice = [f"two names for one thing: {a!r} and {b!r}" for a, b in TWO_NAMES if re.search(a, swedish) and re.search(b, swedish)]
    print("\n".join(missing + untranslated + twice) or "All texts are in the catalogs and have Swedish.")
    print(f"{len(missing)} not in catalog, {len(untranslated)} without Swedish, {len(twice)} with two names")
    return 1 if missing or untranslated or twice else 0


if __name__ == "__main__":
    usage.check(__doc__)
    sys.exit(main())
