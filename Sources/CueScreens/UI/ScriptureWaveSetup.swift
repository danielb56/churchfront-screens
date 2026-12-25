import SwiftUI

/// A Scripture Wave screen's own rows on the Screens page: what it is sending now, anything stopping it, how solid
/// its background is, and a check of the services' Bible slides before they go to air.
struct ScriptureWavePanel: View {
    @Binding var screen: ScreenConfig
    @State private var live = Live.shared
    @State private var checking: Bool
    /// The last check, kept until a reading or the layout changes: it lays out every Bible slide in the services.
    @State private var result: (findings: [ScriptureWave.Finding], total: Int)?

    /// Only the check, of these presentations, for one service's own page.
    private var only: [Presentation]?

    /// `checking`: opened with the check of the services' Bible slides already showing.
    init(screen: Binding<ScreenConfig>, checking: Bool = false, only: [Presentation]? = nil) {
        _screen = screen
        self.only = only
        _checking = State(initialValue: checking)
    }

    var body: some View { if only != nil { check } else { rows } }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                label("SENDING")
                status
            }
            ForEach(problems, id: \.self) { p in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    label("")
                    Text(p).font(Signal.bodySm).foregroundStyle(Signal.warning).fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 8) {
                label("LAYOUT")
                Picker("Scripture layout", selection: Binding(get: { screen.waveLeft == true },
                       set: { screen.waveLeft = $0 ? true : nil })) {
                    Text("Lower third").tag(false)
                    Text("Left panel").tag(true)
                }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 260)
            }
            HStack(spacing: 8) {
                label("BAR")
                Picker("", selection: Binding(get: { nearest(ScriptureWave.opacity(of: screen)) },
                                              set: { screen.plateOpacity = $0 == ScriptureWave.defaultOpacity ? nil : $0 })) {
                    ForEach(ScriptureWave.opacityChoices, id: \.self) { o in
                        Text(ScriptureWave.opacityTitle(o) + (o == ScriptureWave.defaultOpacity ? ", as approved" : "")).tag(o)
                    }
                }.labelsHidden().fixedSize()
                Text("The words and the logo stay solid.").font(Signal.mono(11)).foregroundStyle(Signal.inkSubtle)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                label("LINES")
                Picker("Lines before shrinking", selection: Binding(get: { (screen.waveLeft == true ? screen.waveSideLines : screen.waveLines) ?? 0 },
                        set: { if screen.waveLeft == true { screen.waveSideLines = $0 == 0 ? nil : $0 } else { screen.waveLines = $0 == 0 ? nil : $0 } })) {
                    Text("Auto").tag(0)
                    ForEach(screen.waveLeft == true ? 6...10 : 2...6, id: \.self) { Text(String($0)).tag($0) }
                }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 260)
                .help("Auto sizes the verse by word count. A number sets the preferred line count before shrinking. Extra lines expand the panel.")
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                label("CHECK")
                VStack(alignment: .leading, spacing: 8) {
                    Button(checking ? "Hide the check" : "Check the services' Bible slides") { checking.toggle() }.buttonStyle(.link)
                    if checking { check }
                }
            }
        }
    }

    private func label(_ s: String) -> some View {
        Text(s).font(Signal.label).tracking(12 * 0.09).foregroundStyle(Signal.inkMuted).frame(width: 70, alignment: .leading)
    }

    private func nearest(_ o: Double) -> Double {
        ScriptureWave.opacityChoices.min { abs($0 - o) < abs($1 - o) } ?? ScriptureWave.defaultOpacity
    }

    /// What the feed carries now, in a line.
    @ViewBuilder private var status: some View {
        switch ScriptureWave.liveState(for: screen) {
        case .show(let c):
            let r = c.reading
            let what = "\(r.reference)\(r.translation.isEmpty ? "" : " " + r.translation), \(r.words) words at \(c.percent)%"
            if reaches {
                Text("On the feed: " + what).font(Signal.bodySm).foregroundStyle(Signal.success)
            } else {
                Text("Ready to send: " + what).font(Signal.bodySm).foregroundStyle(Signal.inkMuted)
            }
        case .clear(let why):
            Text("Clear. \(why)").font(Signal.bodySm).foregroundStyle(Signal.inkSubtle)
        case .fault(let why):
            Text("Nothing sent. \(why)").font(Signal.bodySm).foregroundStyle(Signal.warning).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// True when the screen is on, the outputs are on and NDI is there to carry it.
    private var reaches: Bool {
        guard screen.enabled, live.showScreens, NDIFeed.runtime != nil, case .ndi = screen.output else { return false }
        return true
    }

    /// Anything that stops the feed reaching OBS as it should, each in a sentence.
    private var problems: [String] {
        var out: [String] = []
        if !screen.enabled { out.append("This screen is turned off, so nothing is sent.") }
        if !live.showScreens { out.append("The outputs are off, so nothing is sent until they are turned on.") }
        switch screen.output {
        case .ndi(_, let alpha):
            if NDIFeed.runtime == nil { out.append("NDI isn't installed on this Mac. Install the free NDI runtime from ndi.video.") }
            else if screen.enabled, live.showScreens, let e = NDIOutputs.shared.lastError { out.append(e) }
            if !alpha { out.append("Alpha is off, so OBS gets the bar on solid black. Tick Alpha to send it clear.") }
        default:
            out.append("This screen isn't going out over NDI. Choose NDI with alpha as its output for OBS.")
        }
        if !ScriptureWaveFonts.loaded { out.append("The church's typefaces didn't load, so the bar is drawn in the system's.") }
        if HSHWBrand.mark == nil { out.append("The logo file is missing, so the bar is drawn without it.") }
        return out
    }

    private var left: Bool { screen.waveLeft == true }
    private var lines: Int? { left ? screen.waveSideLines : screen.waveLines }

    /// What the check depends on: the readings as last changed, and the layout they are measured in.
    private struct CheckKey: Equatable { var readings: [Reading]; var lines: Int?; var left: Bool
        struct Reading: Equatable { var id: UUID; var modified: Date }
    }

    /// The services' Bible slides that won't show, or show tall, each with a way to split it.
    private var check: some View {
        let readings = only ?? ScriptureWave.serviceReadings()
        return VStack(alignment: .leading, spacing: 8) { if let result { findings(result) } }
            .onChange(of: CheckKey(readings: readings.map { .init(id: $0.id, modified: $0.modified) }, lines: lines, left: left), initial: true) {
                result = ScriptureWave.check(readings, lines: lines, left: left)
            }
    }

    @ViewBuilder private func findings(_ result: (findings: [ScriptureWave.Finding], total: Int)) -> some View {
        let must = result.findings.filter(\.mustFix).count
        if result.total == 0 {
            Text(only == nil ? "The services have no Bible slides yet." : "This service has no Bible slides yet.").font(Signal.bodySm).foregroundStyle(Signal.inkSubtle)
        } else if result.findings.isEmpty {
            Text("All \(result.total) Bible slides in \(only == nil ? "the services" : "this service") fit the bar.").font(Signal.bodySm).foregroundStyle(Signal.success)
        } else {
            Text("\(result.total) Bible slides in \(only == nil ? "the services" : "this service"): \(must) won't show, \(result.findings.count - must) make a tall bar.")
                .font(Signal.bodySm).foregroundStyle(must > 0 ? Signal.warning : Signal.inkMuted)
            ForEach(result.findings) { f in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(f.title).font(Signal.sans(13, .semibold)).foregroundStyle(Signal.ink)
                    Text(words(f)).font(Signal.bodySm).foregroundStyle(f.mustFix ? Signal.warning : Signal.inkMuted).fixedSize(horizontal: false, vertical: true)
                    if splittable(f) {
                        let onScreen = live.slide?.presentationID == f.presentationID || live.announcement?.presentationID == f.presentationID
                        Button("Split at its clauses") {
                            guard DraftExit.allow() else { return }
                            ScriptureWave.splitInPlace(slide: f.slideID, in: f.presentationID, lines: lines, left: left)
                        }
                        .buttonStyle(.link).disabled(onScreen)
                        .help(onScreen ? "This reading is on screen now. Split it when it isn't." : "Makes this slide into shorter ones, cut where a clause ends. Undo takes it back.")
                    }
                }
            }
        }
    }

    private func words(_ f: ScriptureWave.Finding) -> String {
        switch f.kind {
        case .tooLong: "Too long for the bar, so it won't be sent."
        case .unreadable(let why): why
        case .tall(let lines, let height): "\(lines) lines: the bar covers \(Int((height / ScriptureWaveLayout.frame.height * 100).rounded()))% of the picture."
        }
    }

    /// Too long or tall always means more words than one piece holds. The split itself is worked out on the click.
    private func splittable(_ f: ScriptureWave.Finding) -> Bool {
        if case .unreadable = f.kind { false } else { true }
    }
}
