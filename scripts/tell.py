#!/usr/bin/env python3
"""What a look found goes to the owner alone: as an issue in a private repository of ours, never into this one's logs.

    scripts/tell.py "<title>" <file>    the file says what is wrong; an empty one, that all is well. Wrong: an issue with this
                                        title, while none is open (GitHub mails it to the owner). Well again: it is closed
    scripts/tell.py --each <file>       an issue for each line of the file, once: somebody has to look at it

ALARM_APP and ALARM_KEY are the number and the private key of our GitHub App. It may only write issues, and only in the one
repository it is installed on.
"""

from __future__ import annotations

import base64
import json
import os
import subprocess
import sys
import tempfile
import time
import urllib.parse
import urllib.request
from pathlib import Path

API = os.environ.get("API", "https://api.github.com")
OWNER = "Gincioks"


def ask(what: str, token: str, how: str = "GET", **said):
    wanted = urllib.request.Request(API + what, method=how, data=json.dumps(said).encode() if said else None, headers={
        "Authorization": f"Bearer {token}", "Accept": "application/vnd.github+json", "X-GitHub-Api-Version": "2022-11-28",
        "User-Agent": "looks"})
    for wait in (5, 20, None):
        try:
            with urllib.request.urlopen(wanted, timeout=15) as answer:
                return json.load(answer)
        except (OSError, ValueError):
            if wait is None:
                raise
            time.sleep(wait * float(os.environ.get("PACE", "1")))


def part(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def signed(app: str, key: str) -> str:
    """Who we are, for the next minutes (a JWT, RS256)."""
    now = int(time.time())
    text = ".".join(part(json.dumps(each).encode()) for each in ({"alg": "RS256", "typ": "JWT"}, {"iat": now - 60, "exp": now + 300, "iss": app}))
    with tempfile.NamedTemporaryFile("w") as file:
        file.write(key.strip() + "\n")
        file.flush()
        return text + "." + part(subprocess.run(["openssl", "dgst", "-sha256", "-sign", file.name], input=text.encode(),
                                                capture_output=True, check=True).stdout)


class Home:
    """The repository that the App is installed on."""

    def __init__(self) -> None:
        we = signed(os.environ["ALARM_APP"], os.environ["ALARM_KEY"])
        self.bot = ask("/app", we)["slug"] + "[bot]"
        self.token = ask(f"/app/installations/{ask('/app/installations', we)[0]['id']}/access_tokens", we, "POST",
                         permissions={"issues": "write"})["token"]
        (home,) = ask("/installation/repositories", self.token)["repositories"]  # (only one, or this is the wrong set-up)
        if not home["private"]:
            raise SystemExit("Not there: everybody could read it")
        self.issues = f"/repos/{home['full_name']}/issues"

    def ours(self, title: str, state: str) -> list[dict]:
        found = ask(f"{self.issues}?{urllib.parse.urlencode({'state': state, 'creator': self.bot, 'per_page': 100})}", self.token)
        return [each for each in found if each["title"] == title]

    def open(self, title: str, text: str) -> None:
        ask(self.issues, self.token, "POST", title=title, body=text, assignees=[OWNER])

    def close(self, number: int) -> None:
        ask(f"{self.issues}/{number}/comments", self.token, "POST", body="It is well again.")
        ask(f"{self.issues}/{number}", self.token, "PATCH", state="closed")


def main(title: str, wrong: str) -> None:
    home = Home()
    if title == "--each":
        for line in wrong.splitlines():
            if not home.ours(line, "all"):
                home.open(line, "Please have a look at it. This is said only once.")
    elif not wrong:
        for each in home.ours(title, "open"):
            home.close(each["number"])
    elif not home.ours(title, "open"):
        home.open(title, f"```\n{wrong}\n```")  # (so that nothing in it is read as Markdown)


if __name__ == "__main__":
    main(sys.argv[1], Path(sys.argv[2]).read_text(encoding="utf-8").strip())
