# HSHWVersion

HSHWVersion is a modified version of [Churchfront Screens](https://github.com/Churchfront/churchfront-screens),
an open source project by Churchfront LLC, used under the Apache 2.0 license. It is not made, supported or
endorsed by Churchfront. "Churchfront" is Churchfront LLC's trademark, which is why this version has its own
name and icon. Please don't ask Churchfront for help with it.

## Getting the app

Builds are made by GitHub on every push (`.github/workflows/hshwversion.yml`):

- The newest build of the branch being worked on:
  [the test-build release](https://github.com/danielb56/churchfront-screens/releases/tag/test-build).
- Numbered releases: [Releases](https://github.com/danielb56/churchfront-screens/releases).

Download `HSHWVersion.zip`, unzip it and move HSHWVersion to Applications. It runs on Macs with Apple silicon,
macOS 14 or later. It is not signed with an Apple Developer ID, so the first time macOS refuses to open it: try to
open it, then go to System Settings, Privacy & Security and click Open Anyway.

## How it sits beside Churchfront Screens

HSHWVersion has its own app ID (`io.github.danielb56.hshwversion`), so its settings, keychain entries and
permissions are its own. Its library is `Documents/HSHWVersion`, its recordings `Movies/HSHWVersion`, and its
connector is named `hshwversion`. Both apps can be installed on one Mac. To bring songs and playlists across,
export them in one app and import the file in the other.

PraiseCharts search needs a developer key from PraiseCharts; Churchfront's own key is not part of the source.

## How the name is applied

The source here keeps upstream's names, so upstream's updates merge without conflicts. `Tools/fork/apply_name.py`
turns a checkout into HSHWVersion just before a build: the name, the app ID, the folders, the connector name and
the icon. It runs once on a clean checkout, and stops with a message if a line it expects has changed upstream.

To build on a Mac (Xcode 26), use a copy of the checkout, since the script changes files in place:

```sh
git worktree add ../hshwversion-build && cd ../hshwversion-build
python3 Tools/fork/apply_name.py
FAST=1 Tools/make_app.sh release        # makes "Release/HSHWVersion.app"
```

`Tools/fork/make_icon.py` draws the icon (it needs Pillow).

## Taking upstream's updates

```sh
git remote add upstream https://github.com/Churchfront/churchfront-screens
git fetch upstream
git merge upstream/main
```

Then push. If the build stops at "Apply this version's name", upstream changed a line the script edits: update
the `EDITS` list in `Tools/fork/apply_name.py` to match.

## What is different from upstream

- Its own name, app ID, folders, connector name and icon, as above.
- Bible translations. The Berean Standard Bible and World English Bible are built in beside the King James
  Version, and the Bible window has a picker; the pick is the default for typed commands and the connector.
  A church adds its own by putting a file in its library's `Bibles` folder, named for its short name
  (`NIV.json`) and laid out like `Resources/Bibles/KJV.json`: `translation`, `abbreviation`, and `books`, each
  with a `name` and its `chapters` as lists of verses (a verse the translation leaves out is `""`). Add only
  text your church has the right to show. `Tools/fork/make_bibles.py` makes the built in files.
- Lines per slide for imported songs. A setting in Settings, General (As written, or 1 to 6, kept on this Mac)
  sets how plain text, ChordPro and Planning Center song imports split stanzas into slides, and sets the
  starting choice in the paste-lyrics sheet.
