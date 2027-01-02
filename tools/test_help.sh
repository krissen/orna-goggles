#!/bin/sh
# Every tool answers -h and --help with how to run it and exit 0, refuses an option it does not know with exit 2, and writes
# nothing in either case: tools/test_help.sh. It takes every file in tools/ but the ones it names below, so a new tool is tried. The tools run from a copy in a throwaway folder. Needs swift and node.
set -eu
# shellcheck source=/dev/null
. "$(dirname "$0")/usage.sh"
tools=$(cd "$(dirname "$0")" && pwd)
tmp=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/repo" "$tmp/run" "$tmp/bin" "$tmp/built"
cp -R "$tools" "$tmp/repo/tools"
find "$tmp/repo" -name __pycache__ -prune -exec rm -rf {} +
# A tool that does not stop at --help must not reach the network, a phone or a simulator from here.
for name in curl gh xcrun xcodebuild xcodegen; do
    printf '#!/bin/sh\necho "test_help: %s was run" >&2\nexit 99\n' "$name" >"$tmp/bin/$name"
    chmod +x "$tmp/bin/$name"
done
# The ones that are built rather than run, as their heads say.
for name in war_count war_lines; do
    swiftc -parse-as-library -o "$tmp/built/$name" "$tools/../Sources/GogglesCore/War.swift" "$tools/$name.swift"
done
swiftc -parse-as-library -o "$tmp/built/measure_raid" "$tools/../Sources/GogglesCore/RaidHold.swift" "$tmp/repo/tools/measure_raid.swift"
for name in war_names measure_tabs; do
    swiftc -parse-as-library -o "$tmp/built/$name" "$tools/../Sources/GogglesCore/War.swift" "$tools/$name.swift"
done
swiftc -parse-as-library -o "$tmp/built/bar_icons" "$tools/../Sources/GogglesCore/KeyboardText.swift" "$tools/bar_icons.swift"
swiftc -parse-as-library -o "$tmp/built/measure_banner" "$tools/../Sources/GogglesCore/Banner.swift" "$tools/measure_banner.swift"
swiftc -parse-as-library -o "$tmp/built/measure_cost" "$tools/../Sources/GogglesCore/CostLine.swift" "$tmp/repo/tools/measure_cost.swift"
swiftc -parse-as-library -o "$tmp/built/replay_stops" "$tools/../Sources/GogglesCore/Stops.swift" "$tools/replay_stops.swift"
swiftc -parse-as-library -o "$tmp/built/read_item" "$tools"/../Sources/GogglesCore/*.swift "$tools/read_item.swift"
swiftc -parse-as-library -o "$tmp/built/measure_language" "$tools"/../Sources/GogglesCore/*.swift "$tools/measure_language.swift"
swiftc -parse-as-library -o "$tmp/built/notice_matrix" "$tools"/../Sources/GogglesCore/*.swift "$tools/notice_matrix.swift"
swiftc -parse-as-library -o "$tmp/built/measure_raid_log" "$tools"/../Sources/GogglesCore/*.swift "$tools/measure_raid_log.swift"
swiftc -parse-as-library -o "$tmp/built/measure_scroll_pages" "$tools"/../Sources/GogglesCore/*.swift "$tools/measure_scroll_pages.swift"
swiftc -parse-as-library -o "$tmp/built/measure_item_list" "$tools"/../Sources/GogglesCore/*.swift "$tools/measure_item_list.swift"
swiftc -parse-as-library -o "$tmp/built/measure_chart" "$tools"/../Sources/GogglesCore/*.swift "$tools/measure_chart.swift"
for name in about_mock item_list_mock kept_file_mock licences_mock notice_mock raid_views_mock start_heading stops_mock; do
    swiftc -parse-as-library -o "$tmp/built/$name" "$tools/mock_kit.swift" "$tools/$name.swift"
done
swiftc -parse-as-library -o "$tmp/built/start_rows" "$tools/../App/ScanRow.swift" "$tools/mock_kit.swift" "$tools/start_rows.swift"
export PATH="$tmp/bin:$PATH"
cd "$tmp/run"
files() { find "$tmp/repo" "$tmp/run" | sort; }
before=$(files)

failed=0
checked=0
try() { # wanted exit status, argument, command...
    want=$1 argument=$2
    shift 2
    code=0
    out=$("$@" "$argument" 2>&1) || code=$?
    checked=$((checked + 1))
    if [ "$code" != "$want" ] || [ -z "$out" ] || [ "$(files)" != "$before" ]; then
        failed=$((failed + 1))
        echo "FAIL: $* $argument: exit $code, wanted $want: $(echo "$out" | head -3)"
        [ "$(files)" = "$before" ] || { echo "  it wrote a file"; before=$(files); }
    fi
}
for tool in "$tmp"/repo/tools/* "$tmp"/repo/tools/replay/*; do
    case ${tool##*/} in
        # The replay runner's folder, scenarios and the two sources run.py builds into it; a table of data; what
        # measure_assessment.sh and check_notices_sv.py build; and those tried below, built as their heads say.
        replay | scenarios | Main.swift | Shim.swift | specializations.json | measure_assessment.swift | notices_sv.swift | intro_probe.swift) continue ;;
        about_mock.swift | bar_icons.swift | item_list_mock.swift | kept_file_mock.swift | licences_mock.swift | measure_item_list.swift | measure_language.swift | measure_banner.swift | measure_cost.swift | measure_scroll_pages.swift | measure_tabs.swift | notice_matrix.swift | notice_mock.swift | read_item.swift | replay_stops.swift | start_heading.swift | start_rows.swift | stops_mock.swift | war_names.swift | measure_raid_log.swift | raid_views_mock.swift | measure_chart.swift) continue ;;
        # Not run by themselves: a module, the sourced lines, and the part of measure_assess.py that it builds.
        guard_write.py | jobs.py | usage.py | usage.sh | measure_assess.swift | war_count.swift | war_lines.swift | measure_raid.swift | mock_kit.swift) continue ;;
        *.py) set -- python3 -I "$tool" ;;
        *.sh) set -- "$tool" ;;
        *.swift) set -- swift "$tool" ;;
        *.mjs) set -- node "$tool" ;;
        *) echo "FAIL: ${tool##*/} is a kind of tool this test does not know"; failed=$((failed + 1)); continue ;;
    esac
    try 0 --help "$@"
    try 0 -h "$@"
    # test_local.sh hands its arguments to swift test.
    [ "${tool##*/}" = test_local.sh ] || try 2 --no-such-option "$@"
done
for name in war_count war_lines measure_raid measure_banner measure_cost war_names measure_scroll_pages measure_tabs replay_stops read_item bar_icons about_mock item_list_mock licences_mock measure_item_list measure_language notice_matrix notice_mock start_heading start_rows stops_mock measure_raid_log raid_views_mock measure_chart; do
    try 0 --help "$tmp/built/$name"
    try 0 -h "$tmp/built/$name"
    try 2 --no-such-option "$tmp/built/$name"
done

echo "$checked calls, $failed failed"
[ "$failed" = 0 ]
