# Changelog

All notable changes to Churchfront Screens are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## Unreleased

### Added
- A volume slider for videos. The row of the video that is playing has one, with a speaker to silence it and bring it back.
  It changes that showing only, so a video faded out under someone speaking is not silent the next time. How loud a video
  starts is set beside Sound on its page in Edit. A video with no sound has no slider, and the row says so when the mixer
  has video sound off. Claude can do both: the live command volume <0 to 100>, and adjust_media on an item of a service.
- A whole list of verses can be pasted into the Bible box in Edit: a reading on each line, each with its own translation
  beside it (Psalm 103:8 NKJV). It shows what every line was read as before anything is added, says what is wrong with one
  it can't read, and adds the rest in one press, in order, an item each. One Undo takes them all out. A line it couldn't
  read stays in the box to be put right.
- Songs are found by name first, then by their words. The best match is at the top, the line that matched shows under the
  name, and capitals, accents and punctuation don't matter. Claude's search_library answers in the same order.
- Leaving a slide with words not saved yet always asks, in Show as well as in Edit: Save, Discard Changes or Keep
  Editing. Opening another song, changing the service, closing the editor and quitting all ask. In Show, words typed
  into a slide used to go without a word when another song was opened.
- Pictures, videos and sounds can be used straight from Google Drive, Dropbox, OneDrive or iCloud. Ready says when one the
  service needs is still only online, with a Download button, and when such a folder is signed out. The open service's are
  brought down ahead by themselves.
- Show has a box to put up a verse: type it in a hurry (jn 3 16, 1 cor 13 4 7), read it as it will appear, and press
  Return. Command-B goes to it. The service's place is kept: Next carries on from where it was up to. The box can add the
  verse to the service instead, after its last reading. Spaces in place of the colon now work wherever a verse is typed.
  A version can be typed with it (john 5:6 AMP) and is used for that verse only, so the one that is picked stays. Its
  first letters are enough once they fit one version. The bible command, from Claude or a remote, takes one too.
- Back, beside To logo, puts back what was on before, at the slide it was up to and with its background, and pressed
  again goes the other way. After Clear all it puts back what was cleared. It is there only when there is something to go
  back to.
- A picture of what Next puts up, in the column beside the slides. NEXT, Space and the picture always agree. A song left
  open from before the live one went up no longer takes Next; one opened after it does.
- The slides in the middle follow a picture or video that goes on, as they follow a slide, and a jump to the far end of a
  long service always ends with the live slide in view, whatever size the window has been.
- When the room's display is gone, the live slide says NOT SEEN in amber, not ON AIR, and one notice says what to check. A
  video says what happens when it ends. A live note or verse too long for the stream has a button that splits it.
- Ready check, in the bar in Show: green when a service can start, amber with how many things to fix. It looks at the
  screens, whether today's service is open, empty slots, missing files, a graphic dated for another day, what goes to OBS,
  notes and verses too long for the stream, the speaker follower and the sound output. Each has a button that puts it
  right or goes to it. It changes nothing by itself. It is also in the menus, with a way to
  see which display is which and a test sound.
- Edit is simpler: the service on the left, what was picked in the middle, and songs, pictures and videos, Bible passages
  and notes to add on the right, or with the + beside each heading. A slide's words are typed straight into its box and
  save by themselves, and a song that is on the screens doesn't change until Save is pressed.
- A picture or video has a page of its own in Edit: its name in the list, what a video does when it ends, its sound, and
  swapping it for another in one press. The list says which videos loop and which play once.
- Undo says in words what it will take back, one spell of typing is one step, and files dropped or chosen in the Open
  window can be undone.
- NEXT carries on from the right place after a verse, a picture or a video from outside the service comes and goes, and
  Undo no longer sometimes does nothing after a call from Claude that changed nothing.
- Settings is six pages: Screens, Words and backgrounds, Sound, Library and backups, Claude, and What we use. What is
  rarely needed is under More on each.
- Its Screens page shows everything that leaves this Mac with its live picture, says whether each one is working, and
  warns when the words are going to a tablet or to a display that isn't connected, with one button to move them. A
  service's own verses and notes can be checked there for ones that are too long.
- Turning off or deleting a screen asks first, and Undo brings it back as it was, with a notice where the screens are
  listed that says which one and has an Undo button. Undo used to leave a screen off, and gave a deleted one back with
  nowhere to go. Undoing any other change still never touches a screen, and Command-1 still hides every screen at once
  without asking. When every screen is off, Show says so instead of calling them hidden.
- Each screen in Settings has a switch. Turned off, it moves to a Turned off list at the bottom that is always open, and its
  switch there puts it back as it was. It used to be folded away, and turning one off was under More. Turn it on, in Show
  and in Ready, turns the room's screen on instead of opening a window to find it in.
- What we use: switch off the parts a church doesn't need, and they go from every window, menu and key. Nothing is
  deleted, anything running stays until it is stopped and says so, and after updating whatever the library already uses
  stays on.
- Claude, through the connector (0.2.4), can check what is ready (ready_check), start next week's service
  (start_next_week), and go back to what was on (live: back to last). A verse it puts up sits beside the service, which
  keeps its place, and get_now says what NEXT and Back put up and whether the room can see what is live.
- Start next week: keeps a service as it is, dated, in a Past services folder, and carries the same service on to its next
  date with the kinds of thing you tick (headings, pictures and videos, and other slides to begin with). The service keeps
  its name and its place in the list, one Undo takes it back, and nothing changes while any of it is on the screens.
- Add Notes for OBS, on the Screens page, sends the live notes slide over NDI as a panel down the left of the picture, for
  OBS to put beside a camera. It has the slide's heading, its points as large as fits, and each point's opening phrase in
  gold. A verse that goes live shows in the same panel. Notes still never reach the Scripture Wave bar. The Screens page lists
  the services' notes that are too long to read on a phone, and splits them between points.
- While a Notes screen is going out, the app says on this Mac when notes go live and when they come down
  (org.hshw.stream-notes, yes or no and how to frame the speaker, never words or pictures), so a camera follower running beside OBS can bring up the notes
  layout and frame the speaker at once. Verses, songs and titles of a few words don't count as notes.
- Follow, a drawer beside Macros in Show mode and a tab in the tools, for a library with a Notes screen. It sets how
  OBS frames the speaker beside live notes: wide, full body, torso up or face, a zoom on top of it, and how quickly
  the picture moves. It says whether the follower beside OBS is running and following, and when the camera is enlarged
  enough to look soft. The settings are kept on this Mac. The camera stays in OBS.
- Stop following, on the Follow drawer's own bar (Option-Command-F), puts the camera beside the notes straight back to
  its plain picture, not zoomed and not moving, and Follow again goes back to the speaker. The notes stay up. It is on
  again each time the app opens, and Ready check says when it is stopped. Claude can do both (follow_speaker).
- Who to follow can be chosen: the Follow drawer shows a still from the camera with a box around each person, and a click
  picks one. Automatic goes back to finding the speaker by itself. The still is only asked for while choosing.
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
- One sizing box everywhere: a theme's text box, an object on a slide, a picture in Edit media, a stage item and a screen
  on a canvas all have the same eight handles. The side or corner being pulled follows the pointer and the opposite one
  stays exactly where it is, also for a turned object. Themes, stage items, pictures and canvas screens had one corner
  only. In Edit media a corner keeps the picture's shape and a side stretches it. Hold Shift to keep any box's shape, and
  Command or Option to place it freely. Themes and canvas screens are saved once, when the drag ends, not at every step.
- In Edit, what is added goes right under the item that is picked, and what is added next goes under that. It used to go
  to the end of the section, to be found and dragged up. The + beside a heading still adds to the end of its section, and
  Add to the end to the end of the service.
- Left out of the menus unless every button or every editing tool is on: Customise Show Mode, Program and Next, Service and
  Media Browser. The two switches for those are only in Settings > What we use > More. File > Bible is gone: verses are
  added in Edit or put up from Show, and a translation is added in Settings > Words and backgrounds.
- The fades aren't under the slides in Show, where they were easy to change by accident. They are as they were set, and in
  Settings > Words and backgrounds, with one screen's own fades beside them.
- There is one Screens page, in Settings. The Screen Setup window and the All screen settings page are gone, and what only
  they had (adding a screen, swapping two displays of the same model) is on it. Canvases and Blackmagic outputs have a
  page of their own when Video walls and capture cards is on in What we use. Every button that opened the old window opens
  this page.
- Setup is no longer a mode beside Show, Edit and Stream. It was the same six pages as Settings, so the settings button and
  Command-comma are the one way in. The setup command and the connector's screen_setup window open Settings.
- Show mode shows only what runs a service. The toolbar keeps Next, the item arrows, Clear all, To logo, the clock and
  Settings. Overlays and Messages appear there only while one is up. The switch for the cue lists, each song's settings
  button and the pane buttons are gone, and Edit shows on the song that is live. "Show every button in Show mode", in
  Settings > What we use > More, brings it all back (preference show_extras).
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
- Moving the mixer's video or main fader while a video is still fading in is kept. The fade used to carry on to where the
  fader had been.
- The level meter follows a video's own volume.
- The slide editor's key listener is let go when the editor closes. It used to stay in memory until the app quit, about
  5 KB for each opening.
- The picked row of the service, library and playlist lists can be read while the list has the keyboard. Its name was the
  app's blue on the blue macOS fills the row with. It is white now, whichever highlight the row has.
- A screen always moves to the slide that is live. It takes the live slide in each time it draws, and every screen draws
  again just after a slide changes, so none can stay on the last slide's words. A stream with a lower third no longer
  takes every redraw for a change of words.
- Media, a macro or a song section dragged out of the app and let go over the desktop no longer leaves a file there.
- Quitting with a panel open (Import, Bible, a question) works. Command-Q and Quit in the Dock used to do nothing, with
  no word why. The question before quitting now says that the open panel will be lost.
- The operator window's red close button asks before the window goes, and Cancel leaves everything as it was. Cancel used
  to bring the same question back for ever, with the window already closed.
- Going over everything in this update turned up faults in it, put right here:
  - NEXT. After Clear all it carries on from where the service was, where it used to start the service again. It never
    puts up a song that was only looked at in Edit, one taken out of the service, or one whose slides are all hidden. An
    item taken out while it is on leaves its place, so Next goes on from there. A song opened in the window starts with
    the first slide of its own arrangement, and Back returns to a music playlist and to an announcement's background.
  - Typing. Words waiting for Save stay with their slide when it is copied, duplicated, dragged or dropped on, when a
    slide beside it is added or taken away, and when Claude is asked to change it, which it now refuses. A library that
    can't be saved is tried again every 30 seconds, and Setup and Quit say so.
  - A song that is in a service twice and corrected while its second copy is live: the screens go over to the corrected one
    on Save. They used to keep the old words while the page said Saved.
  - A reading the church has changed is never made over by asking for the same verses again. The verse box shows the
    church's own words when it has them, reads "jn 3:16, 18" and a full stop at the end, and refuses a range typed
    backwards instead of dropping half of it.
  - What the screens are doing. A display held back because this window is on it, a screen left in a window, and a room's
    screen that is turned off are no longer called working. An unplugged second monitor's picture no longer goes over the
    operator's own display. Plugging in a display no longer shows the desktop in the room for a moment.
  - In Show the Delete and Cut keys no longer take the slide out of the song. A click there both picks a slide and puts it
    up, so the key took words off the screens and out of the library. The slide's own menu still deletes it, asks
    first, and says that Undo puts it back.
  - Turning a screen's output to nothing, turning it off with its switch, or taking away its last part asks first, as the
    other ways of turning one off do. Undo and Redo keep the order things were done in when Claude changes something between.
  - Two quick presses of a + are two steps for Undo. Several files dropped on an empty slot all go in, are kept in the
    media list, and can be undone. A file the app can't show is named instead of being passed over.
  - A picture or video saved again under the same name by another app is read again when this app comes to the front, and a
    graphic Claude makes again shows at once. It used to need the app reopened.
  - Notes for the stream. A numbered list keeps its title, a heading can be a question, bullets set as a list show, and
    splitting a slide keeps the look of each word and doesn't play its sound again. A verse's slide reused for other words
    in a message isn't sent as that verse. Undoing a split while a later piece is live stays on the same words.
  - Ready check. An empty service and a room's screen in a window count as things to fix, a file on a hidden slide doesn't,
    and with the outputs off it no longer blames the speaker follower. Opening another service while it works no longer
    holds the window.
  - A video that rests on its last picture plays again when it is pressed. The same video cleared and put on again at
    once no longer goes black in the room, and one cleared, played and cleared again no longer runs on unseen. A music
    playlist whose files are all missing stops, where it froze the app.
  - A box still being typed in when its screen, look, theme or macro is deleted writes to nothing. It could crash the app
    or change the next one in the list.
  - Setup. A MIDI message set to go to every port no longer crashes its page. The test picture never goes to a feed for
    OBS, and neither it nor the numbers on the displays can cover something that is live. The name of a feed is taken when
    Return is pressed; each letter used to close the feed and open another. Two screens can't send under one name.
  - Moving the library takes its Bibles, and a copy that fails part way is cleared up. A restore says how many
    presentations it couldn't read, and stops if it can't back up what is there first.
  - What we use. Another library opened on this Mac keeps the parts it uses, sounds in the media list can always be found, a
    song with an order of its own can always have it changed, and Claude's page stays while it may act without asking.
  - Start next week leaves Past services alone, wants a later date, and goes by the day in a service's name. The service in
    use is never the copy just kept, on the day itself either.
  - Streaming from the app: the app no longer quits when the streaming program stops by itself, and quitting while
    recording leaves a file that opens.
- Claude can't delete something that is on the screens, and deleting anything asks first. It keeps the names and settings
  of a service's items when it puts them in another order, can add after a picture or video that is on, is told
  today's date by this Mac's clock, and says when a group, theme, date or service doesn't exist instead of leaving it out.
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
