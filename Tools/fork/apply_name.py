#!/usr/bin/env python3
"""Gives this version its own name, app ID, folders, connector name and icon, in place, before a build.

The source in the repository keeps the names of the project it is based on, so that project's updates merge
without conflicts. This script changes a checkout into this version: run it once on a clean checkout (the
build workflow does), then build. It refuses to run twice, and it stops if a line it expects is gone, so a
change in the upstream source is noticed instead of shipping a half renamed app.

Usage: python3 Tools/fork/apply_name.py          (from anywhere; works on the checkout it lives in)
"""
import json
import os
import plistlib
import shutil
import sys

NAME = "HSHWVersion"                              # shown to people: app, windows, folders, NDI outputs
APP_ID = "io.github.danielb56.hshwversion"        # settings, keychain and drag types are kept under this
CONNECTOR = "hshwversion"                         # the connector's name in an MCP client
HOME_URL = "https://github.com/danielb56/churchfront-screens"

UPSTREAM_NAME = "Churchfront Screens"
UPSTREAM_APP_ID = "com.churchfront.cuescreens"
KEEP = "{{UPSTREAM_NAME}}"                        # stands for the upstream name where it must stay

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
MARKER = os.path.join(ROOT, "Tools", "fork", ".applied")

# What is built or packed into the app. Documents (README, CHANGELOG, LICENSE, NOTICE) are left as written.
RENAMED_TREES = ["Sources", "Tools", "Connector", "Resources/Info.plist"]
SKIPPED = [os.path.join("Tools", "fork")]
TEXT_TYPES = {".swift", ".c", ".h", ".cpp", ".mm", ".m", ".sh", ".py", ".json", ".plist", ".entitlements", ".md"}

# (file, text as upstream wrote it, text for this version). Each must be found exactly once.
EDITS = [
    # Where the app says who makes it. The upstream name stays where the sentence is about upstream.
    ("Sources/CueScreens/UI/Settings.swift",
     "Churchfront Screens is an independent project by Churchfront. It isn't",
     NAME + " is a modified version of " + KEEP + ", an open source project by Churchfront LLC. "
     "It is not made, supported or endorsed by Churchfront. It isn't"),
    ("Sources/CueScreens/App.swift",
     'Link("Churchfront support: churchfront.com", destination: URL(string: "https://churchfront.com")!)',
     'Link("' + NAME + ' on GitHub", destination: URL(string: "' + HOME_URL + '")!)'),
    # The connector: its own name, so an MCP client can hold it beside the upstream one.
    ("Sources/CueScreensMCP/main.swift",
     '"serverInfo": ["name": "churchfront-screens"',
     '"serverInfo": ["name": "' + CONNECTOR + '"'),
    ("Sources/CueScreens/Assistant/Connector.swift",
     'n.contains("churchfront-screens") || n.contains("cuescreens")',
     'n.contains("' + CONNECTOR + '")'),
    ("Connector/manifest.json",
     '"name": "churchfront-screens"',
     '"name": "' + CONNECTOR + '"'),
    ("Connector/manifest.json",
     '"name": "Churchfront",\n    "url": "https://churchfront.com"',
     '"name": "' + NAME + ' (based on ' + KEEP + ' by Churchfront)",\n    "url": "' + HOME_URL + '"'),
    ("Connector/manifest.json",
     '"homepage": "https://churchfront.com"',
     '"homepage": "' + HOME_URL + '"'),
    ("Connector/manifest.json",
     "Churchfront Screens is an independent Churchfront project, not affiliated with or endorsed by Renewed Vision;",
     NAME + " is a modified version of " + KEEP + " by Churchfront. It is not affiliated with or endorsed by "
     "Churchfront or Renewed Vision;"),
    # Folders the upstream app also uses, so the two never read or write each other's files.
    ("Sources/CueScreens/Assistant/MCPBridge.swift", '"CueScreens/bridge.json"', '"' + NAME + '/bridge.json"'),
    ("Sources/CueScreensMCP/main.swift", '"CueScreens/bridge.json"', '"' + NAME + '/bridge.json"'),
    ("Tools/dev/bridge.py", "Application Support/CueScreens/bridge.json", "Application Support/" + NAME + "/bridge.json"),
    ("Sources/CueScreens/Engine/SoftLoop.swift", '"CueScreens/Soft Loops"', '"' + NAME + '/Soft Loops"'),
    ("Sources/CueScreens/Engine/ScreensEngine.swift", '"CueScreens Engine"', '"' + NAME + ' Engine"'),
    ("Sources/CueScreens/Engine/Watchdog.swift", '"Library/Logs/CueScreens"', '"Library/Logs/' + NAME + '"'),
    # Upstream's early builds are not this version's: nothing of theirs is copied.
    ("Sources/CueScreens/Model/Migration.swift", 'static let oldNames = ["CueScreen"]', 'static let oldNames: [String] = []'),
    ("Sources/CueScreens/Model/Migration.swift", 'static let oldBundleIDs = ["com.churchfront.cuescreen"]',
     'static let oldBundleIDs: [String] = []'),
    # Upstream keeps using a Documents/CueScreens folder when one is there. This version never does.
    ("Sources/CueScreens/Model/LibraryLocation.swift",
     'static let earlierFolderName = "CueScreens"',
     'static let earlierFolderName = "' + NAME + '"'),
]

# (file in Tools/fork, file it replaces). The upstream icons carry upstream's mark.
ICONS = [
    ("AppIcon.icns", "Resources/AppIcon.icns"),
    ("icon-1024.png", "Design/Logo/mark-icon-1024.png"),
]


def fail(message):
    sys.exit("apply_name: " + message)


def read(rel):
    with open(os.path.join(ROOT, rel), encoding="utf-8") as f:
        return f.read()


def write(rel, text):
    with open(os.path.join(ROOT, rel), "w", encoding="utf-8") as f:
        f.write(text)


def text_files():
    for tree in RENAMED_TREES:
        top = os.path.join(ROOT, tree)
        if os.path.isfile(top):
            yield tree
            continue
        for folder, _, names in os.walk(top):
            rel_folder = os.path.relpath(folder, ROOT)
            if any(rel_folder == s or rel_folder.startswith(s + os.sep) for s in SKIPPED):
                continue
            for n in sorted(names):
                if os.path.splitext(n)[1].lower() in TEXT_TYPES:
                    yield os.path.join(rel_folder, n)


def main():
    if os.path.exists(MARKER):
        fail("already applied to this checkout. Start from a clean one (git stash or a fresh clone).")

    # 1. The edits that need the upstream wording to find their place.
    for rel, old, new in EDITS:
        text = read(rel)
        found = text.count(old)
        if found != 1:
            fail("%s: expected one %r, found %d. Upstream changed this line: update EDITS." % (rel, old, found))
        write(rel, text.replace(old, new))

    # 2. The name and the app ID, everywhere they are built in.
    changed = 0
    for rel in text_files():
        try:
            text = read(rel)
        except UnicodeDecodeError:
            continue
        out = text.replace(UPSTREAM_NAME, NAME).replace(UPSTREAM_APP_ID, APP_ID).replace(KEEP, UPSTREAM_NAME)
        if out != text:
            write(rel, out)
            changed += 1

    # 3. The icons.
    here = os.path.join(ROOT, "Tools", "fork")
    for src, dest in ICONS:
        shutil.copyfile(os.path.join(here, src), os.path.join(ROOT, dest))

    # 4. Checks: the files other tools parse still parse, and say what they should.
    with open(os.path.join(ROOT, "Resources/Info.plist"), "rb") as f:
        info = plistlib.load(f)
    if info.get("CFBundleIdentifier") != APP_ID or info.get("CFBundleName") != NAME:
        fail("Info.plist did not take the name and app ID.")
    manifest = json.loads(read("Connector/manifest.json"))
    if manifest.get("name") != CONNECTOR or manifest.get("display_name") != NAME:
        fail("Connector/manifest.json did not take the connector name.")
    for rel in text_files():
        try:
            text = read(rel)
        except UnicodeDecodeError:
            continue
        if UPSTREAM_APP_ID in text:
            fail("%s still has the upstream app ID." % rel)

    with open(MARKER, "w", encoding="utf-8") as f:
        f.write(NAME + "\n")
    print("apply_name: this checkout now builds %s (%s). %d files changed." % (NAME, APP_ID, changed))


if __name__ == "__main__":
    main()
