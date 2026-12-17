# Changelog

All notable changes to Churchfront Screens are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## Unreleased

### Added
- The Save and Revert buttons wrap onto a second line in a narrow slide panel.
- Simple editing keeps slide navigation keys away from the live show, and can fill an empty slot with scripture.
- Fewer redraws while waiting in Show. Whole-second clocks refresh once per second.
- Plain labels for animations, automatic timing, slide actions and empty slots in simple Edit.
- Save, Discard or Cancel before leaving unsaved slides in simple Edit. A duplicate names its new version before Save.
- Select a slide to change its words. Double-click to open Slides or All words. More options opens the editor drawer.
- Fill an empty slot from the service list. Edit or swap a picture or video by clicking it.
- Simple Edit puts Add to service, Media, Undo, Redo and library search beside the service name.
- Show all editing tools in View and General settings, remembered on this Mac.
- Song credits on screen: a song's name and writers, its copyright owner, its CCLI song number and the church's
  license number, on the first slide, the first and last, or every slide. Off until turned on in Settings, General,
  Song credits, where the license and streaming license numbers go. Each screen's look can use the streaming number
  or leave credits out; a screen with the words as a lower third puts a bottom credit at the top.
- The song editor's Credits button edits a song's writers, copyright owner, year and CCLI song number.
- A picture or video item in a service shows a thumbnail under its name in the run sheet, the size of the slides
  around it. A click on it plays the item. A video's still frame is read off the main thread.

### Changed
- The operator windows and phone remote use the HSHW OLED black theme. Slides keep their own colours and typefaces.
- The library now looks up presentations by ID through an index, avoiding repeated scans of large libraries.
- A scripture slide's reference line ("John 3:16 KJV") is drawn small in the bottom left corner, clear of the verse,
  where it was the verse's last line. Each theme chooses the place (Design, Themes, Text box, Scripture reference:
  a corner, or with the verse as before), so a stream layout can keep it out of a camera's corner. The slides
  themselves are stored as they were. A lower third keeps the reference with the verse.

### Fixed
- Idle sound meters no longer ask Show mode to rebuild every output preview twenty times a second.
  During playback the meter bars update independently of the previews, device menus and track lists.
- Editing words on the canvas keeps the slide's own wrapping, sizing, colours and effects visible while typing.
- Prevent a crash when deleting an item from the stage layout editor.
- The web remote's refusals of cross-site requests answer "403 Forbidden" instead of "403 Error".
- The assistant can add a macro, overlay or other object with its own id written in lower case. It was refused with
  "it doesn't fit the stored shape", and an id already taken got that message instead of saying the id exists.
- A countdown timer set to a huge number of minutes no longer crashes the app when its time is shown.
- Two stage screens with the same name no longer crash the app when the assistant reads what's live.

## 0.2.0 - 2026-12-01

### Added
- MIDI note map: notes select playlists and items, fire slides, clear layers and run macros.
- Presentation API: answers the requests documented for ProPresenter's network API on a port of its own, so
  playback and show apps built for that API can drive the app.
- Follow ProPresenter: shows the slide ProPresenter has live, read through its published API.
- `Tools/dev/run_selftests.sh`, contributor docs and a CI build.

### Changed
- Self-tests are compiled into debug builds only.
- The app's folders and NDI outputs use its name: a new library goes in Documents/Churchfront Screens, recordings in
  Movies/Churchfront Screens, and NDI outputs appear as "Churchfront Screens <name>". A Mac with an existing
  CueScreens folder keeps using it, so no library or recording moves. NDI receivers set up for "CueScreens <name>"
  need to pick the new source name once.
- NDI loads only the shared NDI runtime (installed from ndi.video; it comes with the free NDI SDK for Apple), not
  copies inside NDI's own apps. A Mac with only NDI Tools needs the runtime installed once. Screen Setup links to
  ndi.video next to the NDI output.
- The Chord Charts folder is the folder last picked a chart from, or Documents/Chord Charts, instead of a fixed
  company folder.
- The packaged app and the Claude connector include LICENSE and NOTICE; Settings, About opens them. NOTICE gives the
  KJV text's source and says it isn't public domain in the United Kingdom.
- CI runs the main self-test suite on every pull request.
- Release builds no longer carry the path of the folder they were built in.

### Security
- The new integrations are off in a new library, reach other computers only through Setup > Network, and can't be
  switched on by the Claude connector.
- The web remote keeps its password for the open tab only, not in the browser for good, and an address that gets the
  password wrong five times in a minute is refused for a minute.
- Churchfront Sync over UDP carries only playback position (song, section, transport). Cue and command messages,
  which act on the screens, need a TCP connection, since a UDP sender's address can be faked.
- Apps found on the network by Bonjour (Churchfront Sync playback apps, Churchfront Tracks show feeds) are judged by
  the address they reach, against Setup > Network, before anything they send is acted on or they get slide text.
  Apps on this Mac always pass, whether Bonjour finds them on loopback or the Mac's own network address.
- Changing Setup > Network closes open connections the new setting no longer allows (control ports, Sync and
  Churchfront Tracks).
- Network commands are refused when what they do would put another app's window or a camera on screen, however
  they're worded ("go to camera", a media bin item, a canvas command). Macros and text mappings set up here still can.
- Every connector tool that reads a file back to Claude (import, chord charts, audio timing, documents) asks first
  for a path outside the usual document folders.
- A macro or slide action Claude adds that sends RossTalk asks first, like HTTP, TCP, UDP and OSC. Every action type
  now says whether it sends off this Mac, so a new one can't be missed.
- The Churchfront Tracks address set by hand is the operator's setting; Claude can set it only with a yes.
- Sync, Churchfront Tracks and connector messages have a size limit, and Sync takes at most 32 connections.
- The web remote's password is kept in the keychain (moved from the app's preferences on first launch).
- Release builds ignore the Planning Center test settings (`CUESCREENS_PCO_BASE`, `CUESCREENS_PCO_TOKEN`), so
  Planning Center credentials only ever go to Planning Center.

## 0.1.0

- First public release.
