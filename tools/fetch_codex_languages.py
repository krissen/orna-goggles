#!/usr/bin/env python3
"""Fetch a few pages of Orna's codex in each of the game's languages: tools/fetch_codex_languages.py [--lang CODE]... OUT

OUT is a folder, such as local/codex-languages: the pages are the game's text and are not put in the repository. Each
page is kept as ITEM.CODE.html, with its address and the time in OUT/sources.tsv, and one that is there is not fetched
again. There are two seconds between requests. Then OUT/words.json has what tools/language_mock.swift draws a page from:
for each language the word for "Items" and, for each item, its name, description, tier and stats in the order of the page.
"""
import datetime
import html
import json
import pathlib
import re
import sys
import time
import urllib.request

sys.dont_write_bytecode = True
sys.path.append(str(pathlib.Path(__file__).resolve().parent))  # -I leaves it out
import usage

LANGUAGES = ["en", "de", "fr", "es", "it", "pt-br", "nl", "nb", "pl", "cs", "hu", "ro", "id", "vi", "ru", "uk", "ja", "ko", "zh-hans", "zh-hant"]
# One with every stat, and one with three.
ITEMS = ["mammons-sword", "aaru-helmet"]


def words(page):
    """The page's words, one for each piece of text between tags."""
    page = re.sub(r"(?s)<(script|style|head)\b.*?</\1>|<!--.*?-->", "", page)
    return [word for piece in re.sub(r"<[^>]+>", "\n", page).split("\n") if (word := html.unescape(piece).strip())]


def item(found):
    """The item in a page's words: the second time its name stands there is above its description."""
    tier = next(i for i, word in enumerate(found) if word.startswith("★"))
    stats = [(found[i - 1], found[i]) for i in range(tier + 1, len(found)) if re.fullmatch(r"-?\d[\d  .,]*%?", found[i])]
    return {"name": found[tier - 3], "text": found[tier - 2], "tier": found[tier][1:].strip(), "stats": stats}


def main():
    usage.check(__doc__, "--lang")
    out, languages, arguments = None, [], iter(sys.argv[1:])
    for argument in arguments:
        if argument == "--lang":
            languages.append(next(arguments, ""))
        else:
            out = pathlib.Path(argument)
    if out is None or any(code not in LANGUAGES for code in languages):
        sys.exit(__doc__)
    out.mkdir(parents=True, exist_ok=True)
    told = {}
    for code in languages or LANGUAGES:
        told[code] = {"items": []}
        for name in ITEMS:
            kept = out / f"{name}.{code}.html"
            if not kept.exists():
                address = f"https://playorna.com/codex/items/{name}/?lang={code}"
                with urllib.request.urlopen(urllib.request.Request(address, headers={"User-Agent": "Mozilla/5.0"}), timeout=30) as answer:
                    kept.write_bytes(answer.read())
                with open(out / "sources.tsv", "a") as sources:
                    sources.write(f"{kept.name}\t{address}\t{datetime.datetime.now().astimezone().isoformat(timespec='seconds')}\n")
                time.sleep(2)
            found = words(kept.read_text())
            told[code]["items"].append(item(found))
            # The codex's own row of sections begins with the items.
            told[code]["title"] = found[len(found) - 1 - found[::-1].index(told[code]["items"][-1]["name"]) - 9]
    (out / "words.json").write_text(json.dumps(told, ensure_ascii=False, indent=1))
    for code, page in told.items():
        print(code, page["title"], *(f"{one['name']}: " + ", ".join(f"{label} {value}" for label, value in one["stats"]) for one in page["items"]), sep=" | ")


main()
