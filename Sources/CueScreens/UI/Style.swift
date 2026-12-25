import SwiftUI

/// HSHW dark palette on an OLED black ground. Reserve red and green for live status.
enum Signal {
    static func hex(_ s: String) -> Color { (RGBA(hex: s) ?? .black).color }

    static let bg = hex("#000000")
    static let surface = hex("#050B13")
    static let surfaceHeader = hex("#0D1724")
    static let chrome = bg
    static let surfaceRaised = hex("#182638")
    static let surfaceSunken = bg
    static let line = hex("#2B3C52")
    static let lineStrong = hex("#6B7D94")
    static let ink = hex("#F2F6FC")
    static let inkMuted = hex("#AAB6C7")
    static let inkSubtle = hex("#95A6BD")
    static let accent = hex("#529CFF")
    static let accentStrong = hex("#A3CAFF")
    static let accentSoft = hex("#082650")
    static let action = hex("#004AAD")
    static let actionHover = hex("#005EDB")
    static let onAction = hex("#FFFFFF")
    static let focus = hex("#F0C474")
    static let success = hex("#4FD8C4")
    static let successSoft = hex("#0A2B28")
    static let warning = hex("#F2B84B")
    static let warningSoft = hex("#2E2208")
    static let danger = hex("#FF6B5E")
    static let dangerSoft = hex("#34120F")
    static let onDanger = hex("#121212")
    static let program = hex("#EF4136")         // tally: on air only
    static let preview = hex("#4FD8C4")         // tally: next up
    static let glow = Color(.sRGB, red: 239 / 255, green: 65 / 255, blue: 54 / 255, opacity: 0.28)

    // Radii and heights
    static let rXS: CGFloat = 2, rSM: CGFloat = 4, rMD: CGFloat = 6, rLG: CGFloat = 10
    static let controlSM: CGFloat = 28, controlMD: CGFloat = 36, controlLG: CGFloat = 44

    static func sans(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .custom("Manrope", size: size).weight(weight)
    }
    static func display(_ size: CGFloat) -> Font {
        .custom("Fraunces", size: size).weight(.semibold)
    }
    static let title = display(28)
    static let heading = display(20)
    static let subheading = display(16)
    static let statement = display(20)
    static let body = sans(14)
    static let bodySm = sans(13)
    static let label = sans(12, .bold)          // ALL CAPS, 0.09em
    static let eyebrow = sans(11, .bold)        // ALL CAPS, 0.14em
    static func mono(_ size: CGFloat = 13, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced).monospacedDigit()
    }
    static let readout = Font.system(size: 32, weight: .medium, design: .monospaced).monospacedDigit()
}

/// The names the views were first written with, now pointing at Signal.
enum Brand {
    static let midnight = Signal.bg
    static let grey = Signal.ink
    static let refresh = Signal.accent
    static let well = Signal.surfaceSunken
    static let panel = Signal.surface
    static let raised = Signal.surfaceRaised
    static let hover = Signal.surfaceRaised
    static let line = Signal.line
    static let dim = Signal.inkMuted
    static let faint = Signal.inkSubtle
    static let live = Signal.accent
    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { Signal.sans(size, weight) }
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font { Signal.mono(size, weight) }
}

/// The colour of words or an icon in a list that shows what is picked. While such a list has the keyboard, macOS fills
/// the picked row with its strong highlight, and the app's own colours (its blue most of all) can't be read on that. There
/// they take the colour macOS sets aside for words on it.
private struct RowInk: ViewModifier {
    @Environment(\.backgroundProminence) private var ground
    let color: Color
    func body(content: Content) -> some View {
        content.foregroundStyle(ground == .increased ? Color(nsColor: .alternateSelectedControlTextColor) : color)
    }
}

extension View {
    func rowInk(_ color: Color) -> some View { modifier(RowInk(color: color)) }

    /// Centres text or an SF Symbol on its cap height. SwiftUI centres the line box, which keeps room
    /// for descenders: in a bar, capitals then sit a point high and symbols a point low.
    func centeredOnCaps(_ size: CGFloat) -> some View {
        alignmentGuide(VerticalAlignment.center) { $0[.firstTextBaseline] - size * 0.35 }
    }
}

/// Eyebrow: 11px, bold, ALL CAPS, tracked 0.14em. Accent by default.
struct Caps: View {
    var text: String
    var color: Color = Signal.inkSubtle
    init(_ text: String, color: Color = Signal.inkSubtle) { self.text = text; self.color = color }
    var body: some View {
        Text(text.uppercased()).font(Signal.eyebrow).tracking(11 * 0.14).foregroundStyle(color).centeredOnCaps(11)
    }
}

/// Label: 12px, bold, ALL CAPS, tracked 0.09em. Buttons, tabs, field labels.
struct LabelText: View {
    var text: String
    var size: CGFloat = 12
    init(_ text: String, size: CGFloat = 12) { self.text = text; self.size = size }
    var body: some View {
        Text(text.uppercased()).font(Signal.sans(size, .bold)).tracking(size * 0.09).lineLimit(1).centeredOnCaps(size)
    }
}

struct Hairline: View {
    var vertical = false
    var body: some View {
        Rectangle().fill(Signal.line).frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
    }
}

/// What the operator has selected. Not saved.
@MainActor
@Observable
final class UIState {
    static let shared = UIState()
    enum SidebarMode: String, CaseIterable {
        // Playlists first, then Library (the Ask tab went in). The first is the
        // playlist being run, so it is "Service"; every
        // playlist is listed in the Library.
        case playlists = "Service", library = "Library", looks = "Looks", canvases = "Canvases"
        /// The tabs Show mode leaves. Looks and Canvases are Programmer's.
        @MainActor static var visible: [SidebarMode] {
            allCases.filter { m in
                if m == .looks || m == .canvases { return UIState.shared.mode == .program && !UIState.shared.simpleEditing && WhatWeUse.on(m == .looks ? .looks : .walls) }
                return UIState.shared.shows(m.gate)
            }
        }
        /// Service and Library show slides in the middle; Looks and Canvases have pages of their own.
        var showsSlides: Bool { self == .playlists || self == .library }
        var gate: ShowGate {
            switch self {
            case .playlists: .serviceTab
            case .library, .looks, .canvases: .libraryTab
            }
        }
    }
    enum Tool: String, CaseIterable {
        case timers = "Timers", messages = "Messages", props = "Overlays", macros = "Macros", stage = "Stage", sync = "Sync", record = "Record", follow = "Follow"
        /// The tools Show mode leaves, of the features this church uses. Follow is only for a library that sends notes to OBS.
        @MainActor static var visible: [Tool] {
            allCases.filter { UIState.shared.shows($0.gate) && WhatWeUse.on($0.feature) && ($0 != .follow || Store.shared.show.screens.contains { $0.content == .notes }) }
        }
        /// The feature on What we use it goes with.
        var feature: Feature {
            switch self {
            case .timers: .timers
            case .messages, .props: .messages
            case .macros: .macros
            case .stage: .stage
            case .sync: .tracks
            case .record: .streaming
            case .follow: .follow
            }
        }
        var gate: ShowGate {
            switch self {
            case .timers: .timers
            case .messages: .messages
            case .props: .overlays
            case .macros: .macros
            case .stage: .stage
            case .sync: .sync
            case .record: .record
            case .follow: .follow
            }
        }
        var icon: String {
            switch self {
            case .timers: "timer"
            case .messages: "text.bubble"
            case .props: "square.on.square"
            case .macros: "square.grid.2x2"
            case .stage: "display"
            case .sync: "arrow.triangle.2.circlepath"
            case .record: "record.circle"
            case .follow: "person.crop.rectangle"
            }
        }
    }

    // Check before changing any focus state, so Cancel leaves both the selection and the draft intact.
    private var currentSidebar: SidebarMode = .playlists
    /// A local preference. Two operators sharing a library can use different editing layouts.
    var allEditingTools = UserDefaults.standard.bool(forKey: "showAllEditingTools") {
        didSet {
            UserDefaults.standard.set(allEditingTools, forKey: "showAllEditingTools")
            fitToShowMode()
            if allEditingTools != oldValue { SidebarWidth.modeChanged() }
        }
    }
    var simpleMediaOpen = false
    /// Edit's list of services, under the service's name in the top bar.
    var servicesOpen = false
    /// Edit's right column: which list is open, and the heading or empty slot it adds to when one was picked for it.
    enum AddTab: String, CaseIterable {
        case songs = "Songs", pictures = "Pictures and videos", bible = "Bible", notes = "Notes"
        /// The list with more of the same: what opening an item shows beside it.
        static func of(_ kind: PresentationKind) -> AddTab {
            switch kind { case .song: .songs; case .scripture: .bible; default: .notes }
        }
    }
    var addTab: AddTab = .songs
    /// The heading or empty slot the right column adds to, or the service's own id for its end. Nil adds under the
    /// picked item.
    var addTarget: UUID?
    /// The last thing added under a picked item, for as long as that item stays picked.
    var addedUnder: (picked: UUID, item: UUID)?
    /// Bumped to put the cursor in the right column's search box.
    var addSearch = 0
    var showKeyHelp = false
    var slideOptions = false
    var itemsTab = 0
    var serviceRequest: AddToService?
    var simpleEditing: Bool { mode == .program && !allEditingTools }

    var sidebar: SidebarMode {
        get { currentSidebar }
        set {
            guard newValue == currentSidebar || DraftExit.allow() else { return }
            currentSidebar = newValue
        }
    }
    var presentationID: UUID? {
        get { currentPresentation }
        set {
            guard DraftExit.allow(opening: newValue) else { return }
            currentPresentation = newValue
        }
    }
    private var currentPresentation: UUID? {
        didSet {
            // Its pictures are read before any of its slides is clicked.
            if presentationID != oldValue { PicturesAhead.shared.open(Store.shared.presentation(presentationID)) }
            // Nothing waits for a presentation that isn't open: it was saved or discarded on the way here.
            if let h = Store.shared.heldSlides, h.presentation != presentationID { Store.shared.dropHeldSlides() }
            // A panel open on a service item closes when the window moves to another presentation.
            if let open = itemPanel, let item = Store.shared.playlist(playlistID)?.items.first(where: { $0.id == open }),
               case .presentation(let shown) = item.kind, shown != presentationID {
                itemPanel = nil
            }
            Live.shared.focusPresentationID = presentationID
            if presentationID != oldValue { ServicePictures.shared.changed() }
            // Keep the playlist spot honest when a song is opened some other way.
            if let id = presentationID, let i = itemIndex,
               Live.shared.itemIndex(of: id, in: playlistID, near: i) != i {
                itemIndex = Live.shared.itemIndex(of: id, in: playlistID, near: nil)
            }
        }
    }
    var playlistID: UUID? {
        get { currentPlaylist }
        set {
            guard newValue == currentPlaylist || DraftExit.allow() else { return }
            currentPlaylist = newValue
        }
    }
    private var currentPlaylist: UUID? {
        didSet {
            Live.shared.focusPlaylistID = playlistID
            if playlistID != oldValue { itemPanel = nil; ServicePictures.shared.changed() }
        }
    }
    private var currentItem: Int? { didSet { Live.shared.focusItemIndex = currentItem } }
    var itemIndex: Int? {
        get { currentItem }
        set {
            guard newValue == currentItem || DraftExit.allow() else { return }
            currentItem = newValue
        }
    }
    /// Reordering the service changes the row number without leaving the item.
    func followReorderedItem(_ index: Int?) { currentItem = index }

    private var editorOpen = false
    var editing: Bool {
        get { editorOpen }
        set {
            guard newValue || DraftExit.allow() else { return }
            editorOpen = newValue
            // The editor's More options and the page's popover share this, so one never opens the other.
            slideOptions = false
            if newValue { itemPanel = nil } else { Store.shared.dropHeldSlides() }
        }
    }
    /// The service item whose panel is open in the middle of the window, from its pencil: swap it for
    /// another, or go on to edit it (`ItemPanel`).
    var itemPanel: UUID?
    /// Customizing Show mode: every part shows with a badge to change it.
    var customizingShow = false { didSet { if !customizingShow { fitToShowMode() } } }
    /// Edit mode when Customize Show Mode began: Done goes back to it.
    var customizeFromEdit = false

    /// Moves off a tab or tool that Show mode hides.
    func fitToShowMode() {
        let tabs = SidebarMode.visible
        if !tabs.contains(sidebar), let first = tabs.first { sidebar = first }
        let tools = Tool.visible
        if !tools.contains(tool), let first = tools.first { tool = first }
    }
    /// Moves off whatever went when a feature was turned off.
    func fitToWhatWeUse() {
        fitToShowMode()
        if !Bottom.visible.contains(bottom) { bottom = Bottom.visible.first ?? .media }
        if !InspectorFocus.visible.contains(inspector) { inspector = .slide }
        if !EditTab.visible.contains(editTab) { editTab = .slides }
        setupPlace = setupPlace.fitting
    }
    /// The app's modes. Operator runs Sunday (Show mode's gates still apply), Programmer
    /// builds the show (slides, macros, looks, canvases), Broadcast runs the
    /// live stream. Kept between launches; an older "showMode" setting picks Operator or Programmer.
    enum Mode: String, CaseIterable, Identifiable {
        // Named for what you're doing, in this order: Show, Edit, Stream. What sets the app up is in Settings.
        case operate = "Show", program = "Edit", broadcast = "Stream"
        /// Older mode names, still read from settings and commands.
        static func named(_ s: String) -> Mode? {
            switch s.lowercased() {
            case "show", "operator", "operate": .operate
            case "edit", "programmer", "program": .program
            case "stream", "broadcast": .broadcast
            default: nil
            }
        }
        /// Control-Command and this number switches to it, whether or not Stream is showing.
        var number: Int { switch self { case .operate: 1; case .program: 2; case .broadcast: 3 } }
        var id: String { rawValue }
        /// Stream shows only on a Mac that encodes the stream (What we use, Streaming from this Mac).
        @MainActor static var visible: [Mode] { allCases.filter { $0 != .broadcast || Broadcast.shared.enabled } }
        var icon: String {
            switch self {
            case .operate: "play.rectangle"
            case .program: "rectangle.on.rectangle"
            case .broadcast: "dot.radiowaves.left.and.right"
            }
        }
        var help: String {
            switch self {
            case .operate: "Show (Control-Command-1)"
            case .program: "Edit (Control-Command-2)"
            case .broadcast: "Stream (Control-Command-3)"
            }
        }
    }
    var mode: Mode {
        get { currentMode }
        set {
            guard newValue == currentMode || DraftExit.allow() else { return }
            currentMode = newValue
        }
    }
    private var currentMode: Mode = Mode.named(UserDefaults.standard.string(forKey: "uiMode") ?? "")
        ?? (UserDefaults.standard.bool(forKey: "showMode") || UserDefaults.standard.string(forKey: "uiMode") != nil ? .operate : .program) {
        didSet {
            UserDefaults.standard.set(mode.rawValue, forKey: "uiMode")
            UserDefaults.standard.set(mode == .operate, forKey: "showMode")
            if mode != oldValue { simpleMediaOpen = false; servicesOpen = false; SidebarWidth.modeChanged() }
            if mode != .operate { customizingShow = false }
            // Show mode leaves editing behind: the editor closes, on what is on air, and nothing is left half changed.
            if mode == .operate {
                Store.shared.dropHeldSlides()
                itemPanel = nil
                let live = Live.shared, wasEditing = editing || oldValue == .program
                if editing { editing = false }
                if wasEditing, let c = live.slide ?? live.announcement {
                    presentationID = c.presentationID
                    if let pl = c.playlistID { playlistID = pl; itemIndex = c.itemIndex }
                } else if wasEditing, let at = live.place {
                    // A picture, a video or a sound is on: no song is open instead of it, so Next goes on from it.
                    presentationID = nil; playlistID = at.playlist; itemIndex = at.index
                }
                // An item picked before this isn't where the slides open: what is on is.
                if live.slide != nil || live.place != nil { playlistScroll = nil }
            }
            // Programmer opens its drawer on the macros the first time, so dragging them onto slides is in reach.
            if mode == .program && !simpleEditing && !UserDefaults.standard.bool(forKey: "programmerDockSeeded") {
                UserDefaults.standard.set(true, forKey: "programmerDockSeeded")
                bottom = .macros; browserOff = false
            }
            if !Bottom.visible.contains(bottom) { bottom = mode == .program ? Bottom.visible.first ?? .media : .media }
            fitToShowMode()
        }
    }
    /// Show mode is Operator now. Kept as a switch so commands, menus and gates still work:
    /// on is Operator, off is Programmer.
    var showMode: Bool {
        get { mode == .operate }
        set { mode = newValue ? .operate : .program }
    }
    /// What Programmer's right column shows: the picked slide, the macro open from the drawer,
    /// or the screens and tools column (outputs, timers, messages, overlays, stage, sync, record).
    enum InspectorFocus: String, CaseIterable {
        case slide = "Slide", macro = "Macro", tools = "Tools"
        @MainActor static var visible: [InspectorFocus] { allCases.filter { $0 != .macro || WhatWeUse.on(.macros) } }
    }
    var inspector: InspectorFocus = .slide
    /// Broadcast mode's two pages.
    enum BroadcastPage: String, CaseIterable { case live = "Live", setup = "Setup" }
    var broadcastPage: BroadcastPage = .live
    /// Where Settings is open, kept between launches. The names from before there were six pages still work.
    var setupPlace: SetupPlace = SetupPlace.saved(UserDefaults.standard.string(forKey: "settingsPage") ?? "") ?? .screens {
        didSet { UserDefaults.standard.set(setupPlace.rawValue, forKey: "settingsPage") }
    }
    /// The By the clock panel, opened from the clock strip.
    var clockPanel = false
    /// A service that partly runs by itself: the strip under the toolbar that says what will, with its drawer tab and
    /// button, and new announcements that loop and move on by themselves. Off until asked for, so every slide waits for
    /// the operator. Times already on slides still count, and the strip above the meter still shows them.
    var clockBar: Bool = UserDefaults.standard.bool(forKey: "clockBar") {
        didSet {
            UserDefaults.standard.set(clockBar, forKey: "clockBar")
            if !clockBar { clockPanel = false; if bottom == .clock { bottom = Bottom.visible.first ?? .media } }
        }
    }
    /// The parts of the window most services never touch: clearing overlays and messages, the switch for the cue
    /// lists, each song's settings and Edit in Show mode, and the small buttons for panes, with their items in the View menu.
    /// Off until asked for. One that is in use shows anyway, so whatever is up can always be taken down.
    var showExtras: Bool = UserDefaults.standard.bool(forKey: "showExtras") {
        didSet { UserDefaults.standard.set(showExtras, forKey: "showExtras") }
    }
    /// Show mode with only what runs a service.
    var plainShow: Bool { showMode && !showExtras && !customizingShow }
    /// The Macros drawer in Show mode. The number keys run macros only while it is open, where each key is shown.
    var macrosOpen: Bool = UserDefaults.standard.bool(forKey: "multiviewMacrosOpen") {
        didSet { UserDefaults.standard.set(macrosOpen, forKey: "multiviewMacrosOpen") }
    }
    /// The screen picked on Programmer's Canvases page, and the look and screen picked on its Looks page.
    var canvasScreenID: UUID?
    var canvasID: UUID?
    var lookCell: LookCell?
    struct LookCell: Hashable { var look: UUID; var screen: UUID }
    /// What Edit mode is working on: slides, macros, or the screens and tools column.
    enum EditTab: String, CaseIterable, Identifiable {
        case slides = "Slides", macros = "Macros", tools = "Screens and tools"
        var id: String { rawValue }
        @MainActor static var visible: [EditTab] { allCases.filter { $0 != .macros || WhatWeUse.on(.macros) } }
        var icon: String {
            switch self {
            case .slides: "rectangle.on.rectangle"
            case .macros: "square.grid.2x2"
            case .tools: "slider.horizontal.3"
            }
        }
    }
    var editTab: EditTab = EditTab(rawValue: UserDefaults.standard.string(forKey: "editTab") ?? "") ?? .slides {
        didSet { UserDefaults.standard.set(editTab.rawValue, forKey: "editTab") }
    }
    /// The macro open in Edit mode's Macros tab.
    var macroToEdit: UUID? = UserDefaults.standard.string(forKey: "macroToEdit").flatMap(UUID.init) {
        didSet { UserDefaults.standard.set(macroToEdit?.uuidString ?? "", forKey: "macroToEdit") }
    }
    /// The CueStack panel in the left column. Kept between launches.
    var cueStackPanel: Bool = UserDefaults.standard.bool(forKey: "cueStackPanel") {
        didSet {
            UserDefaults.standard.set(cueStackPanel, forKey: "cueStackPanel")
            // Asking for the cue lists asks for the feature they belong to.
            if cueStackPanel { WhatWeUse.shared.set(.services, true) }
        }
    }
    /// The cue lists are asked for, and outside apps are in use here.
    var cuesShown: Bool { cueStackPanel && WhatWeUse.on(.services) }
    /// A playlist item the slide area should scroll to, set when one is
    /// picked in the sidebar or the service timeline; cleared once done.
    /// Every request bumps `playlistScrollTick`, so picking the same item
    /// again still scrolls even if an earlier request was never taken (the
    /// playlist view wasn't on screen, say from the editor).
    var playlistScroll: UUID? {
        didSet { if playlistScroll != nil { playlistScrollTick &+= 1 } }
    }
    var playlistScrollTick = 0
    /// The slide last clicked in the grid: what Copy, Paste and New slide work from. Clicking another slide
    /// of the same presentation leaves unsaved changes waiting.
    var selectedSlideID: UUID?
    /// Set to show the New slide sheet, after this slide (nil: at the end).
    var newSlideAfter: NewSlideRequest?
    var search = ""
    /// Bumped by Edit > Find in Library: the library's search box takes the cursor.
    var focusSearch = 0
    /// The slide size, set at the foot of the slides and kept between launches.
    var thumbSize: Double = UserDefaults.standard.object(forKey: "thumbSize") as? Double ?? 220 {
        didSet { UserDefaults.standard.set(thumbSize, forKey: "thumbSize") }
    }
    /// Service headers whose section is folded in the service list, kept between launches.
    var foldedHeaders: Set<UUID> = Set((UserDefaults.standard.stringArray(forKey: "foldedHeaders") ?? []).compactMap(UUID.init(uuidString:))) {
        didSet { if foldedHeaders != oldValue { UserDefaults.standard.set(foldedHeaders.map(\.uuidString), forKey: "foldedHeaders") } }
    }
    /// Presentations whose settings row is open above their slides (closed by default).
    var openSettings: Set<UUID> = []
    /// The bottom dock's height, kept between launches.
    var dockHeight: Double = max(UIState.dockMin, UserDefaults.standard.object(forKey: "dockHeight") as? Double ?? UIState.dockDefault) {
        didSet { UserDefaults.standard.set(dockHeight, forKey: "dockHeight") }
    }
    static let dockDefault = 270.0   // the media and audio browser wants room; the service has its own strip
    static let dockMin = 180.0
    /// The Program and Next monitors' height, kept between launches.
    var monitorHeight: Double = UserDefaults.standard.object(forKey: "monitorHeight") as? Double ?? UIState.monitorDefault {
        didSet { UserDefaults.standard.set(monitorHeight, forKey: "monitorHeight") }
    }
    static let monitorDefault = 236.0
    /// The operator's own choice to hide the Program and Next monitors,
    /// kept between launches. Separate from Show mode's gate, which can also hide them.
    var monitorsOff: Bool = UserDefaults.standard.object(forKey: "monitorsOff") as? Bool ?? true {   // off by default
        didSet { UserDefaults.standard.set(monitorsOff, forKey: "monitorsOff") }
    }
    var monitorsVisible: Bool { !simpleEditing && !monitorsOff && shows(.monitors) }
    /// The operator's choice to hide the service rail or the media and audio browser, kept between launches.
    var serviceOff: Bool = UserDefaults.standard.object(forKey: "serviceOff") as? Bool ?? true {   // off by default
        didSet { UserDefaults.standard.set(serviceOff, forKey: "serviceOff") }
    }
    var browserOff: Bool = UserDefaults.standard.object(forKey: "browserOff") as? Bool ?? true {   // off by default
        didSet { UserDefaults.standard.set(browserOff, forKey: "browserOff") }
    }
    var serviceVisible: Bool { !simpleEditing && !serviceOff }
    /// The playlists bin under the service header, open or closed, kept between launches.
    var playlistBinOpen: Bool = UserDefaults.standard.bool(forKey: "playlistBinOpen") {
        didSet { UserDefaults.standard.set(playlistBinOpen, forKey: "playlistBinOpen") }
    }
    var playlistsShowing: Bool { simpleEditing ? servicesOpen : playlistBinOpen }
    /// Option Command 0: the pane under the service's name, or in Edit the list the name opens.
    func togglePlaylists() { if simpleEditing { servicesOpen.toggle() } else { playlistBinOpen.toggle() } }
    var browserVisible: Bool { simpleEditing ? simpleMediaOpen : !browserOff && shows(.bottomDock) }
    /// The Media or Audio button: opens the browser on it, or closes the browser when it's already showing it.
    func toggleBrowser(_ b: Bottom) {
        if simpleEditing { if b == .media { simpleMediaOpen.toggle() }; return }
        if browserVisible && bottom == b { browserOff = true } else { bottom = b; browserOff = false }
    }
    static let monitorMin = 110.0
    /// The inspector's screen previews, above its tools.
    var outputsHeight: Double = UserDefaults.standard.object(forKey: "outputsHeight") as? Double ?? UIState.outputsDefault {
        didSet { UserDefaults.standard.set(outputsHeight, forKey: "outputsHeight") }
    }
    static let outputsDefault = 310.0   // the default layout
    static let outputsMin = 60.0
    /// Library sections the operator has folded away, by name.
    var collapsed: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "libraryCollapsed") ?? []) {
        didSet { UserDefaults.standard.set(Array(collapsed), forKey: "libraryCollapsed") }
    }
    var tool: Tool = Mode.named(UserDefaults.standard.string(forKey: "uiMode") ?? "") == .operate || UserDefaults.standard.bool(forKey: "showMode") ? .messages : .macros
    var bottom: Bottom = .media
    /// The service is its own strip. Programmer's drawer adds the macros (drag onto slides)
    /// and By the clock (everything timed) beside the media and audio.
    enum Bottom: String, CaseIterable {
        case macros = "Macros", clock = "By the clock", media = "Media", audio = "Audio"
        @MainActor static var visible: [Bottom] {
            allCases.filter { b in
                switch b {
                case .macros: UIState.shared.mode == .program && WhatWeUse.on(.macros)
                case .clock: UIState.shared.mode == .program && UIState.shared.clockBar
                case .media: true
                // The sounds in the bin are listed only there, so a library that has some keeps it.
                case .audio: WhatWeUse.on(.music) || Store.shared.show.media.contains { $0.kind == .audio }
                }
            }
        }
    }
    var showImport = false
    var showTiming = false
    var showBible = false
    /// The Ready list, and the service whose next one is being started.
    var showReady = false
    var nextWeek: UUID?
    /// A service item for the list on the left to bring into view.
    var serviceScroll: UUID?
    var showLyricPaste = false
}

extension Store {
    /// A presentation for its editor: read with the slide being changed as it stands, and written through
    /// `edit`, which holds a change to what is in the slide named by `editing` until Save.
    func binding(_ id: UUID, editing slide: UUID? = nil) -> Binding<Presentation> {
        Binding(get: { self.shown(Versions.current(id)) ?? Presentation(id: id, name: "") },
                // An edit to one that has since been removed must not bring back a blank copy.
                set: { if self.presentation(id) != nil { self.edit($0, slide: slide) } })
    }

    var showBinding: Binding<ShowConfig> {
        Binding(get: { self.show }, set: { self.show = $0; self.showChanged() })
    }

    /// One thing in one of the show's lists, for its editor. Found by its id each time, so a box still open when it is
    /// deleted, or when the list moves, never reads past the end or writes to another.
    func item<T: Identifiable>(_ list: WritableKeyPath<ShowConfig, [T]>, _ i: Int) -> Binding<T> where T.ID == UUID {
        let was = show[keyPath: list][i]
        return Binding(get: { self.show[keyPath: list].first { $0.id == was.id } ?? was }, set: { v in
            guard let at = self.show[keyPath: list].firstIndex(where: { $0.id == was.id }) else { return }
            self.show[keyPath: list][at] = v
            self.showChanged()
        })
    }
}

struct PanelHeader: View {
    var title: String
    var trailing: AnyView? = nil
    var body: some View {
        HStack(spacing: 8) {
            Caps(title, color: Signal.inkMuted)
            Spacer()
            if let trailing { trailing }
        }
        .padding(.horizontal, 16).frame(height: 32)
        .background(Signal.surfaceHeader)
    }
}

/// The primary action, at most once per view.
struct PrimaryButton: View {
    var title: String
    var icon: String? = nil
    var height: CGFloat = Signal.controlMD
    var action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                LabelText(title, size: height <= Signal.controlSM ? 11 : 12)
                if let icon { Image(systemName: icon).font(.system(size: 10, weight: .semibold)) }
            }
            .centeredOnCaps(height <= Signal.controlSM ? 11 : 12)   // on the stack: the frame below centres its box
            .foregroundStyle(Signal.onAction)
            .padding(.horizontal, 16)
            .frame(height: height)
            .background(Capsule().fill(hovering ? Signal.actionHover : Signal.action))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

/// Secondary (the default) and quiet buttons. `active` marks a selected
/// choice with the accent wash, not a second primary.
struct PillButton: View {
    var title: String
    var active = false
    var prominent = false          // secondary with a strong border
    var quiet = false
    var height: CGFloat = Signal.controlSM
    var fill = false               // take the full width of a grid cell
    var action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            LabelText(title, size: 11)
                .padding(.horizontal, 12)
                .frame(height: height)
                .frame(minWidth: 40, maxWidth: fill ? .infinity : nil)
                .contentShape(Rectangle())
                .foregroundStyle(active ? Signal.accent : (quiet ? (hovering ? Signal.ink : Signal.inkMuted) : Signal.ink))
                .background(RoundedRectangle(cornerRadius: Signal.rSM).fill(active ? Signal.accentSoft : (hovering ? Signal.surfaceRaised : .clear)))
                .overlay(RoundedRectangle(cornerRadius: Signal.rSM)
                    .stroke(quiet || active ? .clear : (hovering ? Signal.inkSubtle : Signal.lineStrong), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

/// Tabs: ALL CAPS labels, the active one in accent with a 2px underline.
struct Segments<T: Hashable>: View {
    var items: [(T, String)]
    @Binding var selection: T
    var spacing: CGFloat = 20
    var size: CGFloat = 11
    var body: some View {
        // In a narrow column the tabs close up, then shrink, and at the last scroll sideways: never cut off.
        ViewThatFits(in: .horizontal) {
            row(spacing, size)
            row(max(6, spacing * 0.5), size)
            row(6, max(9, size - 1.5))
            ScrollView(.horizontal, showsIndicators: false) { row(6, max(9, size - 1.5)) }
        }
        .overlay(alignment: .bottom) { Hairline() }
    }

    private func row(_ spacing: CGFloat, _ size: CGFloat) -> some View {
        HStack(spacing: spacing) {
            ForEach(items, id: \.0) { item in
                let on = selection == item.0
                Button { selection = item.0 } label: {
                    LabelText(item.1, size: size)
                        .lineLimit(1).fixedSize()
                        .foregroundStyle(on ? Signal.accent : Signal.inkSubtle)
                        .frame(height: 36)
                        .overlay(alignment: .bottom) { Rectangle().fill(on ? Signal.focus : .clear).frame(height: 2) }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }
}

/// The broadcast tally: program is on air, preview is next up.
struct Tally: View {
    enum State { case program, preview, off }
    var state: State
    var label: String
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(state == .program ? Signal.onDanger : (state == .preview ? Signal.preview : Signal.inkSubtle)).frame(width: 7, height: 7)
            Text(label.uppercased()).font(Signal.sans(10, .bold)).tracking(10 * 0.12)
        }
        .foregroundStyle(state == .program ? Signal.onDanger : (state == .preview ? Signal.preview : Signal.inkSubtle))
        .padding(.leading, 7).padding(.trailing, 10).frame(height: 20)
        .background(Capsule().fill(state == .program ? Signal.program : Signal.surfaceSunken))
        .overlay(Capsule().stroke(state == .preview ? Signal.preview : (state == .off ? Signal.line : .clear), lineWidth: 1))
        .background(Capsule().stroke(state == .program ? Signal.glow : .clear, lineWidth: 6))
    }
}

/// A short status word on its own wash.
struct Badge: View {
    enum Tone { case neutral, accent, success, warning, danger }
    var text: String
    var tone: Tone = .neutral
    var dot = false
    var body: some View {
        let (fg, bg): (Color, Color) = {
            switch tone {
            case .neutral: (Signal.inkMuted, Signal.surfaceRaised)
            case .accent: (Signal.accent, Signal.accentSoft)
            case .success: (Signal.success, Signal.successSoft)
            case .warning: (Signal.warning, Signal.warningSoft)
            case .danger: (Signal.danger, Signal.dangerSoft)
            }
        }()
        HStack(spacing: 4) {
            if dot { Circle().fill(fg).frame(width: 6, height: 6) }
            Text(text.uppercased()).font(Signal.sans(10, .bold)).tracking(10 * 0.09)
        }
        .foregroundStyle(fg)
        .padding(.horizontal, 7).frame(height: 20)
        .background(RoundedRectangle(cornerRadius: Signal.rSM).fill(bg))
        .overlay(RoundedRectangle(cornerRadius: Signal.rSM).stroke(tone == .neutral ? Signal.line : .clear))
    }
}

/// The Switch: an instant on and off setting.
struct SignalSwitch: View {
    var label: String
    @Binding var isOn: Bool
    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: 8) {
                ZStack(alignment: isOn ? .trailing : .leading) {
                    Capsule().fill(isOn ? Signal.accent : Signal.surfaceSunken)
                        .overlay(Capsule().stroke(isOn ? Signal.accent : Signal.lineStrong))
                    Circle().fill(isOn ? Signal.bg : Signal.inkSubtle).frame(width: 14, height: 14).padding(2)
                }
                .frame(width: 36, height: 20)
                Text(label).font(Signal.bodySm).foregroundStyle(Signal.ink)
            }
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.14), value: isOn)
    }
}

/// Tabs as an icon over a short name, sharing the width evenly, for a narrow
/// panel with many tools. Names give way to icons alone before they would be
/// cut short; the help text names each tab either way.
struct IconTabs<T: Hashable>: View {
    var items: [(T, String, String)]       // value, name, SF Symbol
    @Binding var selection: T

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(labels: true)
            row(labels: false)
        }
        .overlay(alignment: .bottom) { Hairline() }
    }

    private func row(labels: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.0) { item in
                let on = selection == item.0
                Button { selection = item.0 } label: {
                    VStack(spacing: 3) {
                        Image(systemName: item.2).font(.system(size: 13))
                        if labels { Text(item.1).font(Signal.sans(10, .semibold)).lineLimit(1).fixedSize() }
                    }
                    .foregroundStyle(on ? Signal.accent : Signal.inkMuted)
                    .padding(.horizontal, 4)
                    .frame(maxWidth: .infinity).frame(height: labels ? 44 : 36)
                    .background(on ? Signal.accentSoft : .clear)
                    .overlay(alignment: .bottom) { Rectangle().fill(on ? Signal.focus : .clear).frame(height: 2) }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(item.1)
            }
        }
    }
}
