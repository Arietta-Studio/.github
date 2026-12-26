"""Checks the site in docs/ (arietta.studio) before it goes out: python3 scripts/check_site.py

Every file a page names is there, nothing loads from another site, every picture has its size and its words, the two
languages say the same things in the same places, every voice and every line of the example call has its sound, the
first visit stays small, and no file is over 500 lines."""

import json
import re
import sys
from html.parser import HTMLParser
from pathlib import Path

SITE = Path(__file__).resolve().parent.parent / "docs"
PAGES = {"en": SITE / "index.html", "lt": SITE / "lt" / "index.html"}
HOME = "https://arietta.studio/"
LOADS = {("link", "href"), ("script", "src"), ("img", "src"), ("img", "srcset"), ("source", "src"), ("source", "srcset"), ("video", "poster")}
FIRST = ("site.css", "day.css", "parts.css", "site.js", "img/logo.svg", "img/orb.webp")
FIRST_KB = 150  # the page itself, its fonts and FIRST: all that comes before the first screen shows


class Page(HTMLParser):
    def __init__(self, file: Path):
        super().__init__()
        self.file, self.tags, self.shape = file, [], []
        self.feed(file.read_text(encoding="utf-8"))

    def handle_starttag(self, tag, attrs):
        given = dict(attrs)
        self.tags.append((tag, given))
        self.shape.append((tag, given.get("id"), given.get("class")))

    handle_startendtag = handle_starttag

    def named(self):
        """(where it is named, the address, whether the page loads it by itself)"""
        for tag, given in self.tags:
            for name in ("href", "src", "srcset", "poster"):
                for part in (given.get(name) or "").split(",") if given.get(name) else []:
                    loads = (tag, name) in LOADS and given.get("rel") not in ("canonical", "alternate")
                    yield f"<{tag} {name}>", part.split()[0], loads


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
    own = HOME if language == "en" else f"{HOME}{language}/"
    links = [(given.get("rel"), given.get("hreflang"), given.get("href")) for tag, given in page.tags if tag == "link"]
    for need in [("canonical", None, own), ("alternate", "en", HOME), ("alternate", "lt", f"{HOME}lt/"), ("alternate", "x-default", HOME)]:
        if need not in links:
            wrong.append(f"<link> is missing: {need}")
    shared = next((given.get("content", "") for tag, given in page.tags if tag == "meta" and given.get("property") == "og:image"), "")
    if not shared.startswith(HOME) or not (SITE / shared.removeprefix(HOME)).is_file():
        wrong.append(f"the picture for a shared link is not there: {shared}")
    if sum(tag == "h1" for tag, _ in page.tags) != 1:
        wrong.append("not exactly one <h1>")
    return wrong


def check_sound(language: str, page: Page) -> list[str]:
    """The voices to hear, and the example call: talk/<language>.json has its words, with one sound file for each."""
    wrong = [f"no sound for the voice {given['data-voice']}" for _, given in page.tags
             if "data-voice" in given and not (SITE / "voices" / f"{given['data-voice']}.mp3").is_file()]
    folder = next((given["data-folder"] for _, given in page.tags if "data-folder" in given), "")
    if folder != f"talk/{language}":
        return [*wrong, f"the example call speaks from {folder or 'nowhere'}, not talk/{language}"]
    lines = json.loads((SITE / f"{folder}.json").read_text(encoding="utf-8"))
    wrong += [f"no sound for the call's line {name}" for name in lines if not (SITE / f"{folder}-{name}.mp3").is_file()]
    asked = {given["data-ask"] for _, given in page.tags if "data-ask" in given}
    return wrong + [f"the call has no answer to {name}" for name in sorted(asked - set(lines))]


def main() -> int:
    pages = {language: Page(file) for language, file in PAGES.items()}
    ids = {page.file: {given["id"] for _, given in page.tags if given.get("id")} for page in pages.values()}
    wrong = [f"{language}: {line}" for language, page in pages.items() for line in [*check_page(language, page, ids), *check_sound(language, page)]]
    if pages["en"].shape != pages["lt"].shape:
        at = next((n for n, pair in enumerate(zip(pages["en"].shape, pages["lt"].shape)) if pair[0] != pair[1]), -1)
        wrong.append(f"the two languages differ in what is on the page, first at tag {at}: {pages['en'].shape[at]} / {pages['lt'].shape[at]}")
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
