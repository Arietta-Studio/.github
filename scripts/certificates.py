#!/usr/bin/env python3
"""The public list from which each studio sees whether somebody else has a certificate for its address.

A studio's own computer makes the certificates for its address (<id>.my.arietta.studio). A browser takes a certificate only when it
is in the public lists of all certificates (Certificate Transparency), so one that somebody else got can't stay hidden. Those lists
are far too big for a home computer. SSLMate reads them all and answers for one domain, minutes after a certificate was made. This
script asks it for ours and writes what it says into one file, which every studio fetches and compares with what it made itself.

    scripts/certificates.py <list.json>      brings the file up to date (CERTSPOTTER_KEY: the key of our account there)

.github/workflows/certificates.yml runs it and puts the file on the branch "certificates". GitHub starts it when it has time for it, often
hours after it should: "at" in the file is the time up to which it is whole, and studios say how old it is. It runs here and not on our own server, because the false page this is about would come from somebody who has taken that server.

In the file: serial number, maker, and times. An address is there only as a hash, so that the file is no list of all studios;
what is in it is public already, and nothing in it says whose studio it is.

It ends with 1, so that GitHub writes to us, when a new certificate is for every studio at once or from a maker that studios never
ask, and when SSLMate has not answered for hours.
"""

from __future__ import annotations

import hashlib
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timedelta, timezone
from pathlib import Path

DOMAIN = os.environ.get("DOMAIN", "my.arietta.studio")
SOURCE = os.environ.get("SOURCE", "https://api.certspotter.com/v1/issuances")
MAKERS = ("Let's Encrypt", "Google")  # the ones a studio asks (studio/hubcaddy.py)
PAGES, BEHIND = 2, 8                  # questions in one run, and in one after an hour without: the free account answers ten in an hour
SILENT = timedelta(hours=3)
TIME = "%Y-%m-%dT%H:%M:%SZ"


def hashed(name: str) -> str:
    """As studio/certwatch.py does it."""
    return hashlib.sha256(name.lower().encode()).hexdigest()[:32]


def moment(text: str) -> datetime:
    return datetime.fromisoformat(text.replace("Z", "+00:00")).astimezone(timezone.utc)


def ask(after: str) -> list[dict]:
    query = [("domain", DOMAIN), ("include_subdomains", "true"), ("match_wildcards", "true"),
             *(("expand", each) for each in ("dns_names", "issuer", "serial_number", "discovered_at")), *([("after", after)] if after else [])]
    wanted = urllib.request.Request(f"{SOURCE}?{urllib.parse.urlencode(query)}")
    if key := os.environ.get("CERTSPOTTER_KEY"):
        wanted.add_header("Authorization", f"Bearer {key}")
    for wait in (5, 30, 1):
        try:
            with urllib.request.urlopen(wanted, timeout=60) as answer:
                return json.load(answer)
        except (urllib.error.URLError, TimeoutError, ValueError) as error:
            said = error.read(300).decode(errors="replace") if isinstance(error, urllib.error.HTTPError) else ""
            print(f"No answer: {error} {said}")
            time.sleep(wait)
    raise TimeoutError


def row(one: dict) -> dict:
    names = sorted({name.lower() for name in one["dns_names"] if name.lower().endswith("." + DOMAIN)})
    above = {".".join(name.split(".")[at:]) for name in names for at in range(1, name.count(".") - DOMAIN.count("."))}
    return {"serial": one["serial_number"], "by": one["issuer"].get("friendly_name") or one["issuer"]["name"],
            **{ours: moment(one[theirs]).strftime(TIME) for ours, theirs in
               (("from", "not_before"), ("until", "not_after"), ("seen", "discovered_at"))},
            "names": [hashed(name) for name in names], "below": sorted(hashed(name) for name in above)}


def odd(one: dict) -> str:
    """Why we want a look at this one ("": as always)."""
    if "*." + DOMAIN in one["dns_names"]:
        return "is for every studio at once"
    by = one["issuer"].get("friendly_name") or one["issuer"]["name"]
    return "" if any(maker in by for maker in MAKERS) else f"is from {by}, which no studio asks"


def main(path: Path) -> int:
    try:
        known = json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        known = {"after": "", "certificates": []}
    now, rows, after, wrong = datetime.now(timezone.utc), known["certificates"], known["after"], []
    at = known.get("at", "")
    for _ in range(PAGES if at and now - moment(at) < timedelta(minutes=50) else BEHIND):
        try:
            if not (page := ask(after)):
                at = now.strftime(TIME)
                break
        except TimeoutError:  # (one time is no reason for a mail)
            late = not at or now - moment(at) > SILENT
            print("::error::The list of certificates has not answered for hours" if late else "The next run asks again")
            if after == known["after"]:
                return 1 if late else 0
            wrong += ["The list of certificates stopped answering before its end"] if late else []
            break
        after, at = page[-1]["id"], moment(page[-1]["discovered_at"]).strftime(TIME)  # (whole up to there, when there is more)
        rows += [row(one) for one in page]
        wrong += [f"A new certificate {why}: {SOURCE.rsplit('/', 1)[0]}/issuances/{one['id']}" for one in page if (why := odd(one))]
    rows = [each for each in rows if moment(each["until"]) > now and each["names"]]
    path.write_text(json.dumps({"at": at, "after": after, "certificates": rows}, separators=(",", ":")) + "\n",
                    encoding="utf-8")
    print(f"{len(rows)} certificates, whole up to {at}")
    Path(os.environ.get("GITHUB_STEP_SUMMARY", os.devnull)).write_text("\n".join(wrong), encoding="utf-8")
    for each in wrong:
        print(f"::error::{each}")
    return 1 if wrong else 0


if __name__ == "__main__":
    raise SystemExit(main(Path(sys.argv[1])))
