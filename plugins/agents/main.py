#!/usr/bin/env python3
"""Running flow agents as cards. Picking one shows its pane in the Rex terminal."""
import json
import re
import subprocess
import sys

STATES = {  # state: (order, symbol, words)
    "Stuck": (0, "exclamationmark.triangle", "Stuck"),
    "Waiting": (1, "hand.raised", "Waiting"),
    "Idle": (2, "moon", "Idle"),
    "Working": (3, "gearshape.2", "Working"),
}


def out(*command):
    return subprocess.run(command, capture_output=True, text=True, check=True).stdout


def agents():
    return [a for a in json.loads(out("flow", "status", "--json")) if a["alive"] and a["state"] in STATES]


def show():
    items = []
    for a in sorted(agents(), key=lambda a: (STATES[a["state"]][0], a["slug"])):
        _, symbol, words = STATES[a["state"]]
        detail = f"{words}: {a['detail']}" if a["detail"] else words
        items.append({"id": a["session_id"], "title": a["slug"], "detail": detail[:90], "symbol": symbol})
    print(json.dumps({"items": items}))


def pick(session):
    # The agent's process carries the id of the pane it runs in.
    for line in out("ps", "-axEww", "-o", "command=").splitlines():
        pane = re.search(r"\bREX_BLOCK=(block:[0-9a-f-]+)", line)
        if session in line and pane:
            out("rex", "focus", pane.group(1))
            out("open", "-a", "Rex")
            return
    sys.exit("This agent has no terminal pane.")


if __name__ == "__main__":
    question = json.load(sys.stdin)
    show() if sys.argv[1] == "list" else pick(question["item"])
