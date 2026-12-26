"""Checks the site in docs/ (arietta.studio) before it goes out: python3 scripts/check_site.py

Every file a page names is there, nothing loads from another site, every picture has its size and its words, the two
languages say the same things in the same places, every page tells search engines its address, its other language and
what it is about, every voice and every line of the example call has its sound, the first visit stays small, and no
file is over 500 lines."""

import json
import re
import sys
from html.parser import HTMLParser
from pathlib import Path

SITE = Path(__file__).resolve().parent.parent / "docs"
HOME = "https://arietta.studio/"
PAIRS = [  # every page's folder, in English and in Lithuanian
    ("", "lt/"),
    ("what-can-an-ai-assistant-do/", "lt/ka-gali-di-asistentas/"),
    ("ai-voice-assistant/", "lt/balso-asistentas-lietuviu-kalba/"),
    ("private-ai-assistant/", "lt/privatus-di-asistentas/"),
    ("ai-assistant-telegram/", "lt/di-asistentas-telegram/"),
]
LOADS = {("link", "href"), ("script", "src"), ("img", "src"), ("img", "srcset"), ("source", "src"), ("source", "srcset"), ("video", "poster")}
FIRST = ("site.css", "day.css", "parts.css", "guide.css", "site.js", "img/logo.svg", "img/orb.webp")
FIRST_KB = 150  # the page itself, its fonts and FIRST: all that comes before the first screen shows


class Page(HTMLParser):
    def __init__(self, file: Path):
        super().__init__()
        self.file, self.tags, self.shape, self.title, self.data, self.inside = file, [], [], "", "", None
        self.feed(file.read_text(encoding="utf-8"))

    def handle_starttag(self, tag, attrs):
        given = dict(attrs)
        self.tags.append((tag, given))
        self.shape.append((tag, given.get("id"), given.get("class")))
        self.inside = "title" if tag == "title" else "data" if given.get("type") == "application/ld+json" else self.inside

    handle_startendtag = handle_starttag

    def handle_endtag(self, tag):
        self.inside = None if tag in ("title", "script") else self.inside

    def handle_data(self, data):
        if self.inside:
            setattr(self, self.inside, getattr(self, self.inside) + data)

    def meta(self, name):
        return next((given.get("content") or "" for tag, given in self.tags if tag == "meta" and name in (given.get("name"), given.get("property"))), "")

    def named(self):
        """(where it is named, the address, whether the page loads it by itself)"""
        for tag, given in self.tags:
            for name in ("href", "src", "srcset", "poster"):
                for part in (given.get(name) or "").split(",") if given.get(name) else []:
                    loads = (tag, name) in LOADS and given.get("rel") not in ("canonical", "alternate")
                    yield f"<{tag} {name}>", part.split()[0], loads


def check_search(page: Page, folder: str, pair: tuple[str, str]) -> list[str]:
    """What a search engine and a shared link need: the title, the description, the addresses, the picture, the data."""
    wrong = []
    links = [(given.get("rel"), given.get("hreflang"), given.get("href")) for tag, given in page.tags if tag == "link"]
    english, lithuanian = (HOME + name for name in pair)
    for need in [("canonical", None, HOME + folder), ("alternate", "en", english), ("alternate", "lt", lithuanian), ("alternate", "x-default", english)]:
        if need not in links:
            wrong.append(f"<link> is missing: {need}")
    if not 20 <= len(page.title) <= 75:
        wrong.append(f"the title has {len(page.title)} letters: 20 to 75 is good")
    if not 100 <= len(page.meta("description")) <= 175:
        wrong.append(f"the description has {len(page.meta('description'))} letters: 100 to 175 is good")
    if page.meta("og:url") != HOME + folder:
        wrong.append(f"og:url is {page.meta('og:url')}")
    shared = page.meta("og:image")
    if not shared.startswith(HOME) or not (SITE / shared.removeprefix(HOME)).is_file():
        wrong.append(f"the picture for a shared link is not there: {shared}")
    try:
        json.loads(page.data)
    except ValueError as error:
        wrong.append(f"the structured data can't be read: {error}")
    return wrong


def check_page(language: str, page: Page, ids: dict) -> list[str]:
    wrong = []
    for where, address, loads in page.named():
        if re.match(r"https?:", address):
            if loads:
                wrong.append(f"{where} loads from another site: {address}")
            continue
        path, _, part = address.partition("#")
        target = (page.file.parent / path).resolve() if path else page.file
        target = target / "index.html" if target.is_dir() else target
        if not target.is_file() or not target.is_relative_to(SITE):
            wrong.append(f"{where} names a file that is not there: {address}")
        elif part and part not in ids.get(target, set()):
            wrong.append(f"{where} goes to a part that is not there: {address}")
    for tag, given in page.tags:
        if tag == "img" and not (given.get("alt") is not None and given.get("width") and given.get("height")):  # alt="": only decoration
            wrong.append(f"a picture without its words or size: {given.get('src')}")
        if tag == "html" and given.get("lang") != language:
            wrong.append(f"lang is {given.get('lang')}, not {language}")
    if sum(tag == "h1" for tag, _ in page.tags) != 1:
        wrong.append("not exactly one <h1>")
    return wrong


def check_voices(page: Page) -> list[str]:
    return [f"no sound for the voice {given['data-voice']}" for _, given in page.tags
            if "data-voice" in given and not (SITE / "voices" / f"{given['data-voice']}.mp3").is_file()]


def check_call(language: str, page: Page) -> list[str]:
    """The example call on the first page: talk/<language>.json has its words, with one sound file for each."""
    folder = next((given["data-folder"] for _, given in page.tags if "data-folder" in given), "")
    if folder != f"talk/{language}":
        return [f"the example call speaks from {folder or 'nowhere'}, not talk/{language}"]
    lines = json.loads((SITE / f"{folder}.json").read_text(encoding="utf-8"))
    wrong = [f"no sound for the call's line {name}" for name in lines if not (SITE / f"{folder}-{name}.mp3").is_file()]
    asked = {given["data-ask"] for _, given in page.tags if "data-ask" in given}
    return wrong + [f"the call has no answer to {name}" for name in sorted(asked - set(lines))]


def check_pair(pair: tuple[str, str], pages: dict, ids: dict) -> list[str]:
    wrong = []
    for language, folder in zip(("en", "lt"), pair):
        page = pages[folder]
        found = [*check_page(language, page, ids), *check_search(page, folder, pair), *check_voices(page)]
        if pair == PAIRS[0]:
            found += check_call(language, page)
        wrong += [f"/{folder}: {line}" for line in found]
    one, two = (pages[folder].shape for folder in pair)
    if one != two:
        at = next((n for n, (a, b) in enumerate(zip(one, two)) if a != b), min(len(one), len(two)) - 1)
        wrong.append(f"/{pair[1]}: differs from the English page in what is on it, first at tag {at}: {one[at]} / {two[at]}")
    return wrong


def main() -> int:
    pages = {folder: Page(SITE / folder / "index.html") for pair in PAIRS for folder in pair}
    ids = {page.file: {given["id"] for _, given in page.tags if given.get("id")} for page in pages.values()}
    wrong = [line for pair in PAIRS for line in check_pair(pair, pages, ids)]
    listed = set(re.findall(r"<loc>([^<]+)</loc>", (SITE / "sitemap.xml").read_text(encoding="utf-8")))
    wrong += [f"sitemap.xml and the pages differ: {address}" for address in sorted(listed ^ {HOME + folder for folder in pages})]
    built = {file.parent for file in SITE.rglob("index.html")}
    wrong += [f"a page that is not in PAIRS: {folder.relative_to(SITE)}" for folder in sorted(built - {page.file.parent for page in pages.values()})]
    for look in SITE.glob("*.css"):
        for name in re.findall(r'url\("?([^")]+)', look.read_text(encoding="utf-8")):
            if not name.startswith("data:") and not (SITE / name).is_file():
                wrong.append(f"{look.name} names a file that is not there: {name}")
    first = [SITE / "index.html", *(SITE / name for name in FIRST), *SITE.glob("fonts/*.woff2")]
    size = sum(file.stat().st_size for file in first) / 1024
    if size > FIRST_KB:
        wrong.append(f"the first screen weighs {size:.0f} KB, more than {FIRST_KB}")
    for file in [*SITE.rglob("*"), Path(__file__)]:
        if file.suffix in {".html", ".css", ".js", ".py"} and len(file.read_text(encoding="utf-8").splitlines()) > 500:
            wrong.append(f"{file.name} is over 500 lines")
    print("\n".join(wrong) or f"ok: {len(pages)} pages, first screen {size:.0f} KB before compression")
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main())
