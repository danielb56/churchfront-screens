# Changelog

All notable changes to Churchfront Screens are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## Unreleased

### Added
- Add Notes for OBS, in Screen Setup, sends the live notes slide over NDI as a panel down the left of the picture, for
  OBS to put beside a camera. It has the slide's heading, its points as large as fits, and each point's opening phrase in
  gold. A verse that goes live shows in the same panel. Notes still never reach the Scripture Wave bar. Screen Setup lists
  the services' notes that are too long to read on a phone, and splits them between points.
- While a Notes screen is going out, the app says on this Mac when notes go live and when they come down
  (org.hshw.stream-notes, yes or no and nothing else), so a camera follower running beside OBS can bring up the notes
  layout and frame the speaker at once. Verses, songs and titles of a few words don't count as notes.
- Follow, a drawer beside Macros in Show mode and a tab in the tools, for a library with a Notes screen. It sets how
  OBS frames the speaker beside live notes: wide, full body, torso up or face, a zoom on top of it, and how quickly
  the picture moves. It says whether the follower beside OBS is running and following, and when the camera is enlarged
  enough to look soft. The settings are kept on this Mac. The camera stays in OBS and never comes into the app.
- Claude, through the connector (0.2.3), can use what is new: follow_speaker sets the shot, zoom and speed, check_notes
  finds and splits notes too long for the stream, and edit_playlist moves a whole section or folds it. It is told that one
  thing is on at a time and how the Scripture Wave and Notes screens reach OBS.
- Claude has make_notes: given headings and points, the app makes notes slides in one format, splits long ones and says
  what to look at. The format's rules are in the tool, so every Claude that uses the app follows the same ones.
- The service list folds a section to its header with the arrow beside its name; Option-click does every section. A
  folded header shows how many items it holds, or that one of them is on air or next. Folding is kept on this Mac and
  changes nothing about the service.
- Dragging a header moves its whole section, and never splits another one. Move section up and Move section down are in
  its right-click menu. With Option held, a header moves alone, as it used to.
- Scripture Wave: a screen can show only the live Bible slide, as the Wave bar over a clear picture, for OBS or a
  switcher to lay over a camera. It has a lower third and a left panel layout, sizes the words in five steps by the
  length of the whole verse, and can aim for a number of lines before it makes them smaller.
- Pictures and videos have a Custom size, with width and height set apart by dragging a corner in the media editor or
  with sliders.
- Lower thirds can take their second line from the last line of the words, such as a scripture reference, and set how
  many lines the first may use.
- The assistant can set a Custom media size (`adjust_media` width and height) and a Scripture Wave screen's layout and
  lines (`set_screen` wave_layout and wave_lines), and reads them back in `get_show`.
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
- Show mode shows only what runs a service. The toolbar keeps Next, the item arrows, Clear all, To logo, the clock and
  Settings. Overlays and Messages appear there only while one is up. The switch for the cue lists, each song's settings
  button and the pane buttons are gone, and Edit shows on the song that is live. "Show every button in Show mode", in the
  View menu and General settings, brings it all back (preference show_extras). Nothing was taken out of the View menu.
- The pictures beside the slides in Show mode are of the screens that are working. A display shows while it is connected.
  A feed for OBS joins it only while something is on it: the Scripture Wave for a verse, Notes for notes. Two pictures
  are drawn small enough to be seen whole. A display that is unplugged is said in words, with a button to choose another,
  and is never marked LIVE; a green dot used to show whenever an output had been chosen. "Every screen, all the time", in
  the column's menu, is how it was.
- Macros in Show mode are bigger and say what they do. New macro makes one from what is on now, from anything in the
  service, or from a file, and a right-click changes, moves or deletes one. The search box and the list wait until there
  are more than eight.
- The number keys run macros only while the Macros drawer is open, and never one that takes everything off the screens.
  They used to run with the drawer shut, so a stray 3 could black out every screen.
- Building the app packs the Claude connector again when it has changed. A copy left from an earlier build used to go in.
- The By the clock strip under the toolbar, with its drawer tab and button, is off until asked for (preference clock_bar).
  With it off, a new announcement waits for the operator like any other slide, and Claude is told never to give a slide
  a time unless asked: both used to make announcements that changed every 8 to 10 seconds. Times already on slides still
  work, and the strip above the meter still shows them.
- One thing is on at a time. A song, Bible reading, sermon point, announcement, picture, video or sound takes the place
  of whatever was on, with a quick fade: words no longer lie over a video, and a sound no longer plays on under what
  comes after it. A sound clears the screens. Overlays, messages and timers stay up until they are cleared. Media or a
  sound on a presentation's own slides plays on through that presentation, and a macro can still put several things up
  together: its first takes the place of what was on and the rest join it.
- Next and Previous go through every item of a service: slides, announcements, pictures, videos and sounds. They used to
  pass over pictures, videos and sounds. After a video that isn't in the service, Next goes on from the slide it
  replaced and Previous brings that slide back. A song opened while a video plays is what Next starts.
- The service list marks a sound while it plays, and "Next" is always the item after the one that is on. The Next monitor
  shows a coming picture, video or sound.
- The Slide, Media, Audio and Announcements clear buttons are gone from the toolbar and the live panel: Clear all does
  their work. Overlays, Messages and To logo stay, and so do F2, F3 and the clear commands for remotes, MIDI and macros.
  Clear to logo stops a sound too. Music playlists show only in a library that already has some.
- Every NDI output with alpha now sends colour that isn't multiplied by the alpha, as NDI defines it. Soft edges no
  longer come out dark in a receiver that follows NDI. A receiver set to treat the source as premultiplied needs that
  setting turned off. NDI outputs without alpha say so, which lets NDI send them faster.
- Dragging a corner of a picture or video on a slide keeps its shape; dragging a side stretches it.
- NDI outputs are named "Churchfront Screens <name>" in the source again; a renamed build names them for itself.
- The operator windows and phone remote use the HSHW OLED black theme. Slides keep their own colours and typefaces.
- The library now looks up presentations by ID through an index, avoiding repeated scans of large libraries.
- A scripture slide's reference line ("John 3:16 KJV") is drawn small in the bottom left corner, clear of the verse,
  where it was the verse's last line. Each theme chooses the place (Design, Themes, Text box, Scripture reference:
  a corner, or with the verse as before), so a stream layout can keep it out of a camera's corner. The slides
  themselves are stored as they were. A lower third keeps the reference with the verse.

### Fixed
- Claude no longer opens the app by starting up or beginning a new chat. The connector (0.2.3) lists its tools from
  the open app, the copy saved last time, or a copy packaged with it; only using a tool opens the app.
- A slide leaving a display for a picture or video fades out whole. Its background used to vanish at once, a flash of
  black before the picture came in.
- The Scripture Wave reaches OBS as the slide changes. OBS's NDI source plays frames by their timecodes and held a still
  bar until its time came round (0.7 s late with two stills a second, seconds late after any gap). Each frame is now
  stamped as a break in the timing, so it is shown as it arrives; a still bar goes out once a second, and at once when a
  receiver joins.
- The Mac and its displays stay awake while an output is on, media or music plays, or the app is streaming or recording.
  Before, words over a still picture could leave the screens to dim and turn off in the middle of a service.
- A presentation file that can't be read is reported and never saved over by a new one of the same name. A damaged
  show.json that can't be moved aside is no longer saved over.
- Pictures are read off the main thread: the open presentation's and the next slide's ahead of time, and thumbnails in the
  background, so a large picture that has been read ahead no longer holds the window the first time it is shown. Photos
  far larger than any screen take no more memory than two 4K pictures. How many are kept ready follows the Mac's memory.
- Moving to another service lets go of the last one's pictures a few seconds later. Pictures both use stay, and so does
  anything still live.
- When the Mac is nearly out of memory the app lets go of pictures it isn't showing, and says so in the activity log.
- Quitting closes NDI outputs first and sends clear frames for Scripture Wave, so a receiver isn't left holding a verse.
- The assistant changing or deleting a screen no longer closes and reopens every full screen output.
- Resizing a picture on a slide no longer uses over a gigabyte. Kept pictures are limited by the memory they take.
- A video placed on a slide is drawn at its Custom size, position and blur, as its still is, and again when its box changes.
  A video that isn't the shape of its box fills it on the video outputs, as on the screens, rather than being squashed.
- Scripture Wave keeps the reference out of the verse for any translation name, such as "NIV-UK" or one of several words.
- Splitting a long verse follows the layout it is shown in, and splitting a piece again keeps every piece one size.
- Scripture Wave's check in Screen Setup runs when something it reads changes, not on every redraw.
- A still picture is handed to outputs, recordings and streams again instead of being drawn for every frame, and one that
  had just faded in is sent finished.
- Editing one song no longer redraws the words on every output, a Scripture Wave verse change draws only its words, and a
  stage screen is redrawn each second only when it shows something that moves.
- Hiding or removing a Scripture Wave output no longer holds the window while it closes.
- A blank line after a lower third's words no longer empties its second line.
- The media editor's size handle stays in reach, stops at the sliders' limit, and its preview plays at the chosen speed.
- The assistant's Scripture Wave background is limited to 25% to 100% solid, as documented.
- The Live page's preview is no longer redrawn four times a second while streaming or recording.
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
