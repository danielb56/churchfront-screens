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

- Sound meters sample twenty times a second, but only notify the display when a level changes.
  The output previews, mixer, audio bin and Audio setup page leave those updates to small views
  of their own (`AudioReadout`), so silence and playback both cost less work.

- Its own name, app ID, folders, connector name and icon, as above.
- Bible translations. The Berean Standard Bible and World English Bible are built in beside the King James
  Version, and the Bible window has a picker; the pick is the default for typed commands and the connector.
  A church adds its own by putting a file in its library's `Bibles` folder, named for its short name
  (`NIV.json`, or Settings > Words and backgrounds > Add a translation, which opens it) and laid out like `Resources/Bibles/KJV.json`: `translation`, `abbreviation`, and `books`, each
  with a `name` and its `chapters` as lists of verses (a verse the translation leaves out is `""`). Add only
  text your church has the right to show. `Tools/fork/make_bibles.py` makes the built in files.
- The Bible window. A passage is picked from lists (book, chapter and verse, to a chapter and verse; the end
  stays on the start until it is changed) or typed, switched at the bottom left and remembered. Every verse
  is a slide of its own, in the window, in typed commands and from the connector's `bible` tool (which still
  takes `max_chars` to gather verses by size). Add to service leaves the window open for the next reading.
  `Sources/CueScreens/Bible/BiblePick.swift`.
- A list of verses, pasted into the Bible box in Edit (`Sources/CueScreens/Bible/VerseList.swift`): each line is a
  reading with a translation of its own, found by its short name or its full one, before or after the reference.
- PowerPoint and Google Slides. A `.pptx` file, a Google Slides link (shared as anyone with the link) or a
  `.gslides` shortcut comes in from the Import window, a drop on the Library, or the connector's
  `import_library`, in the way picked in the Import window: as pictures (each slide drawn as it was made) or
  as text (each slide's words, taking the library's theme). Speaker notes come in either way. Drawing a
  PowerPoint file is done by Keynote on the Mac, which asks for permission the first time; Google draws its
  own decks. A deck whose name is taken is numbered, so a newer copy of this week's slides comes in beside
  the old one. `Sources/CueScreens/Import/SlideDeckImport.swift`.
- The Service tab, in Edit: a + under the service adds to it, under the selected item. Add song and Add slides
  (messages, announcements, scripture made before and the rest) each open a list of what the library already
  has, narrowed as you type by name or by the words on the slides, with a button to make a new one; Add
  scripture opens the Bible window, and what is added there goes under the selected item, each reading
  under the one before; Add media
  lists the media bin's pictures and videos the same way, or takes a file from disk, and puts one in as an
  item of its own; a header or a placeholder is named before it goes in, with the header names the church already uses offered. A
  right-click on an item has Duplicate, which puts the item in again under it. In the lists, a row under
  the pointer shows a pencil, which opens that presentation's slides in the editor, and a bin, which asks
  before it moves it to the Trash and names the services it is in.
- Versions. A presentation duplicated in a service is the same presentation twice: nothing new appears in
  the library, and a fix made from the original shows in both. The first time the duplicate's name, words or
  look is changed from its own place in the service, it becomes a presentation of its own, named with the
  next free number ("Amazing Grace 2") unless it was given a name, and the original stays as it was. The
  arrangement, the key and recorded timing don't count as a change. Duplicate in the Library, and the
  connector's, make a numbered copy straight away. Copies from before, named "… copy" and matching their
  original, go to the Trash when the app opens, and their place in a service uses the original.
  `Sources/CueScreens/UI/Versions.swift`.
- Slides are saved with Save. A change to what is in a slide (its words, its boxes, how they look, what goes
  with it), made in the editor or the slide panel, is held until Save is pressed (or Command-S). Until then
  the library keeps the slide as it was, so the screens and the stream do too. Changes wait across the slides
  of one presentation: moving to another slide, or adding one, leaves them waiting, and Save keeps them all
  at once ("3 slides not saved"). Closing the editor, opening another presentation or switching to Show mode
  without Save asks first in simple editing. With all editing tools shown, leaving puts them back. A slide added, moved or removed, the name and the look are saved as they are
  made. A duplicate in a service becomes a version of its own when its slide
  is saved, and the words box says so, with the name it will take, before Save is pressed. In the editor's
  header Revert, Save and Close without saving go to a second row when the window is too narrow for them,
  and in a small window the header folds to three short rows; it takes the width it is given and no more,
  so it no longer pushes its column wider and shifts what is under it. The top bar does the same in a small
  window: the app's name goes first, then the clock, then the words beside icons (`Toolbar.Fit`). `Sources/CueScreens/UI/SlideDraft.swift`.
- The side columns drag narrower, down to 220 (`SidebarWidth`), and their tab strips close up, shrink and at
  the last scroll sideways instead of being cut off (`Segments`). The right column is one column for Show and
  Edit, so it keeps its width when the mode changes, and both columns go back to where they were dragged
  after a visit to Stream.
- The middle keeps at least 560 points (`SidebarWidth.middleMinimum`) however wide a side column is dragged,
  and is clipped to its own space, so its strips are not crushed and nothing of it shows under the right
  column. The right column is one real container for Show and Edit (a `ZStack`; a `Group` made two columns
  of them), a change of mode puts both columns back where they were dragged and is not itself saved as a
  drag (`SidebarWidth.modeChanged`), and drags are saved in every mode. The fades are set in one place in
  Edit mode, not two.
- The Words box in Edit mode's right column is as tall as its words, up to a limit, however the slide was
  picked. In a short editor the slide gives up height first and then the Layers, Notes and Chords boxes make
  way (`EditorFit`), and the editor is clipped to its own space. The top bar's clock is a view of its own
  (`ToolbarClock`), so the bar is not worked out again every second.
- The strip under the slides has the slide size, and the fades too with every button of Show mode on. It folds in a
  narrow middle: the word "Transitions" gives way
  to its picture and the slider to its two buttons, and at the last it scrolls sideways (`SlideSizeBar.steps`).
  A text box's handles are drawn just outside its outline, off the words (`Handle.place`). The editor's header
  has a two-row form with Done at the end of the second row, and a very short editor keeps its row of slides
  whole by letting the slide go lower. In Edit mode's right column ON AIR goes under the title when the
  column is narrow.
- The two-second look at the Mac's sound devices is asked off the main thread (`AudioOutput.poll`), so a slow
  answer from the system while devices come and go cannot hold up the window. The live item's slide count
  is plain on the picked row of the service, where the on-air colour was hard to read.
- The top bar picks its own steps, starting with the clear buttons' words (`Toolbar.Fit.wide`). Before, the
  clear buttons chose for themselves, which made every step look too wide and the narrowest was always used.
- Bold taken off one word in a bold box shows while typing, the formatting bar's "Selected words" label sits
  after the buttons so none moves, the slide panel beside the editor follows the slide being edited, and
  shows no slide while a picture's or video's panel is open.
- Figtree, the app's typeface and the usual one for slides, now comes with the app (`Resources/Fonts`, under
  the SIL Open Font License) and is registered at launch (`AppFonts`). Before, a Mac without Figtree
  installed drew another font and none of the weights: nothing was semibold or bold in the window, and Bold
  did nothing to slide words set in Figtree. `Signal.sans` falls back to the system font if it is ever missing.
- Command with the up or down arrow (next and previous service item) no longer puts a slide on the screens
  while words are being typed or a presentation is open for editing (`ItemKeys`).
- A slide added in the editor is saved at once so it can be worked on, but counts as not saved: Revert, or
  leaving without Save, takes it out again (`HeldSlides.added`).
- The top bar has one more step for the narrowest window (`Toolbar.Fit.tight`): smaller gaps, no logo, and the
  Outputs switch without its word. The Customise Show mode button, which drew nothing, has an icon. The box
  being typed in on a slide is solid, so the slide's own copy of the words no longer shows through it.
- Resting the pointer on something says its name in a few words ("Next slide (Space)", "Media", "Save"),
  not a sentence about it (`HoverName` holds the rule). Icon buttons that said nothing now say what they are.
  The grey lines that explained a control under it are gone from the Show and Edit screens, the item panels
  and the editors; what is left is a short line where there is nothing to show yet, where something is locked,
  where a format has to be typed, and under the words box of a duplicate ("Saves as ..."). The Settings pages and
  Settings keep their explanations for now.
- A new message, announcement or set of slides starts as one blank slide in a plain group, and its slides are
  named Slide 1, Slide 2 and on (`PlaySlide.caption`), with no Title and Points sections to fill in. Imported
  decks, which arrive in the same plain group, are named the same way.
- The bar over the slide in the simple editor changes only the selected words when some of a box's words are
  selected while typing on the slide: font, size, bold, italic and colour go on those words (`WordPick`,
  over the per-word looks the full editor already had). With nothing selected, or all of it, the bar changes
  the whole box as before.
- Show mode closes the slide editor, on the item that is on air.
- A service item under the pointer shows a pencil at its right, in Show mode as in Edit. It opens the
  item's panel where the slides are (also "Swap or edit…" in its right-click menu). From the panel the item
  is swapped for another the library already has, keeping its place in the service, or opened to be
  changed: a song or slides in the editor, a picture or video in its player settings. A click on a row of
  the swap list opens it to show every slide of that presentation, three across, before it is swapped in.
  A video swapped for a
  video keeps the sound and the ending the one before it had. A picture's panel and pencil use a picture's
  words (how it looks, not how it plays), and the note after a media swap says the one that left is still in
  the media bin when it is. In the service list a picture has a picture's icon, a picture or video that is
  on screen is marked as a live song is (its row, "On air", the service's dot, and Next on the item a video
  would go on to), and while a panel is open its row is the one selected. Edit mode's
  Changes list names a change to one service item as that ("Changed a service item"), keeps "the service
  order" for something added, removed or moved, and lists nothing when a settings window is closed as it
  was opened (`Model/ChangeLog.swift`). A reading's panel opens on its verses, read
  back from its name and groups, which are picked again and kept with Update verses; a reading no other
  item uses is made again where it is, and one that is used elsewhere or is on screen is left alone while
  the item gets its own. Swapping or updating what is on screen asks first. A header's pencil turns its
  name into a box to type in. The + under the service shows in Show mode too. All of it follows Show
  mode's locks for slides and for the service. `Sources/CueScreens/UI/ItemPanel.swift`.
- The list of cameras is kept between redraws. Asking macOS for its cameras is a round trip to its camera
  service; the media pane on Cameras and inputs asked on every redraw, and every camera's name asked again,
  which held the window up (a recording of the app showed about a third of the main thread there). The list
  is now asked for once at launch, again when a device is plugged in or pulled out, and otherwise every few
  seconds, always off the main thread. `Sources/CueScreens/Engine/KeptList.swift`.
- A video can go on by itself. Beside Loop, Hold and Clear, a video's ending can be "Go to the next item":
  the service's next presentation goes live on its first slide (or its next picture or video plays), past
  headers and placeholders. A video item in a service has it as a switch in its right-click menu; it loops
  otherwise. The connector sets it with `at_end: next`.
- A folder that keeps the media bin in step. A folder shown in the media or audio browser can be given a
  rule, from its right-click menu (Sync to the media bin) or as it is chosen: its pictures, videos and
  sounds, and those in the folders inside it, go in the media bin as they arrive, and a file that leaves the
  folder leaves the bin. Nothing is copied or moved. The folder is read every few seconds, so it works for a
  folder on a file server or a cloud drive; a file still being copied in waits until it is whole, and a
  folder that is away or reads as empty takes nothing out of the bin. The connector sets it with
  `syncsToBin` on a `media_folder`. `Sources/CueScreens/Engine/FolderSync.swift`.
- The connector can see. `get_picture` answers with a picture of a slide as it will look, of a screen as it
  looks now, or of the app's own window, so an agent can check its work by looking
  (`Sources/CueScreens/Assistant/SightTools.swift`). The pictures are drawn by the app from its own slides and
  windows; nothing else on the Mac is captured.
- Unattended use. Settings, Claude has "Let Claude act without asking" under More, off by default and kept on
  the Mac, outside the library and outside what the tools can read or change. On, the connector's questions
  (starting a stream or a new stream address, a new playback computer to follow, reading a file outside the
  usual folders, a new place on the network the show sends to, moving something to the Trash) are answered
  yes and noted in the activity log. The settings the tools never change (`ObjectTools.operatorOnlyControlKeys`)
  stay that way.
- The connector reaches what the menus do. The `app` tool covers redo, save, backups (make, list, restore),
  exporting to a file, duplicating a presentation, playlist, service item or slide, selecting a slide or
  service item in the operator's window, reopening the outputs, identifying displays, test patterns, and
  this Mac's preferences (default translation, how slide decks come in, lines per slide for imported songs,
  which panels show). Restoring a
  backup and saving a file outside the usual folders ask first, and `delete_object` now asks before a
  presentation goes to the Trash, as `delete_presentation` does. Left to a person on purpose: moving or
  switching the library, relaunching, a capture card's keying profile, API keys and the unattended switch.
  `Sources/CueScreens/Assistant/AppTools.swift`. It also lists this Mac's audio outputs and inputs and
  chooses the output, opens and closes the app's windows, sheets and browsers (the design
  window, Settings on a page, Import, Bible and the rest) so `get_picture` can show them, reads a media
  folder again, and reads or sets the stream's quality and bitrate (`AppToolsMore.swift`).
- Two connector fixes: `delete_object` takes a macro, prop, media item or playlist out of the groups and
  folders that listed it, as the app's own delete buttons do, and `update_presentation` turning a
  presentation into an announcement switches looping on, as the editor does.
- Lines per slide for imported songs. A setting in Settings, General (As written, or 1 to 6, kept on this Mac)
  sets how plain text, ChordPro and Planning Center song imports split stanzas into slides, and sets the
  starting choice in the paste-lyrics sheet. The connector reads and sets it with the `app` tool's
  preferences (`import_lines_per_slide`).
- A reading's reference sits in a corner. A scripture slide keeps its reference ("John 3:16 KJV") as the last
  line of its words, and on screen that line is drawn small in the bottom left corner with the verse stopping
  short of it. A theme chooses another corner, or the verse's last line as before (Design, Themes, Text box,
  Scripture reference; the connector's `set_theme` takes `reference`), so each screen's look places it: a
  stream layout with a camera box bottom left puts it bottom right. Only a slide whose last line is its own
  label, with or without a translation's short name, is drawn this way, and a lower third keeps the
  reference with the verse. `Sources/CueScreens/Render/ScriptureReference.swift`.
- A service's pictures and videos show what they are. In the run sheet (the service's slides in one scroll) a
  picture or video item had only its file's name; it now has a thumbnail under the name, in the slide grid's
  own columns so it is the size of the slides around it, outlined while it is on screen. A click plays it, as
  Play does, under Show mode's lock for firing slides. A video's still frame is read off the main thread
  (`StillFrames.warm`), so a service of large videos doesn't hold the window. A sound keeps its row alone, and
  a missing file shows a warning. `MediaThumb` in `Sources/CueScreens/UI/PlaylistSlides.swift`.
- Simple editing is the default in Edit. View or Settings, General can show all editing tools on this Mac.
- Simple Edit leaves Service, Library, the slides and the Slide panel. Media opens separately.
  The last change can still be undone beside the daily count. Show keeps its own panel choices.
- Simple Edit keeps slide settings under More options. Fill replaces an empty slot in place.
  Picture and video clicks open editing controls without starting playback.
- Simple Edit selects without firing. Double-click or Edit opens Slides and All words. Both share slide drafts.
  The editor drawer opens one of Settings, Layers, Notes and Chords at a time.
- Leaving a slide draft in simple Edit asks before changing the selected service item, closing the editor,
  switching mode, showing all tools or quitting. Cancel keeps the draft on its original item.
- Simple Edit calls builds animations and placeholders empty slots. Slide actions are under Also do this,
  and the slide timer is under Automatic timing. The full editing layout keeps its familiar labels.
- Stopped duration timers and idle video playheads no longer refresh their views repeatedly.
  Clocks showing whole seconds redraw once per second. Running timers and cue checks retain quarter-second precision.
- In simple Edit, arrows, Space and group letters leave the live slide alone. Emergency clear keys still work.
  Service shows its own run sheet, Library shows the selected presentation, and only the selected copy is highlighted.
- A slide selected through the connector follows its service row or opens the Library. The connector leaves unsaved drafts alone.
