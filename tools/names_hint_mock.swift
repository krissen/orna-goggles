// Draws two places for the War page's hint about fetching players' names (issue #183): A, a row over the war's pairs,
// and B, a row in the same style beside the link Names. Names and kingdoms are invented.
//
//   swiftc -parse-as-library -o local/names_hint_mock tools/mock_kit.swift tools/names_hint_mock.swift
//   local/names_hint_mock local/names-hint-mocks.png                        (run from the repository root)
//
// A sketch to choose from, not the app's code.

import SwiftUI

private let hint = "Names can be misread. The app can fetch their spelling from your kingdom's web page."

private struct Hint: View {
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle").font(.system(size: 20)).foregroundStyle(Game.tint)
            Text(hint).font(Game.text(13)).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "xmark").font(.system(size: 14)).foregroundStyle(Game.tint)
        }
        .padding(.horizontal, 16).padding(.vertical, 10).background(Game.bar)
        .overlay(alignment: .bottom) { Color.white.opacity(0.12).frame(height: 0.5) }
    }
}

private struct Pairs: View {
    var body: some View {
        Text("Attack          Defense").font(Game.text(15)).foregroundStyle(Game.tint).frame(maxWidth: .infinity).padding(.vertical, 8)
        Head(title: "Attack")
        Row("Alder", .value("Gorse"), "Won")
        Row("Cedar", .value("Hazel"), "Lost")
        Row("Elm", .value("Fir"), "No action")
    }
}

private struct War: View {
    let above: Bool
    var body: some View {
        Phone(title: "War", size: CGSize(width: 375, height: 812)) {
            Row("Against", .value("Southmarch"))
            Row("Read", .value("Today"))
            Row("Result", .value("Defeat"))
            if above { Hint() }
            Pairs()
            Head(title: "Add")
            Row("Scan screenshots")
            if !above { Hint() }
            Row("Names", .link(""))
        }
    }
}

@main struct NamesHintMock {
    @MainActor static func main() {
        draw("names_hint_mock") {
            HStack(alignment: .top, spacing: 30) {
                Captioned(caption: "A: over the pairs", width: 375) { War(above: true) }
                Captioned(caption: "B: beside Names", width: 375) { War(above: false) }
            }
        }
    }
}
