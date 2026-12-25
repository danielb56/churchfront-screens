import SwiftUI

/// A Notes screen's own rows on the Screens page: what it is sending now, and the services' notes slides that would be
/// hard to read on a phone, each with a way to split it.
struct StreamNotesPanel: View {
    var screen: ScreenConfig
    /// Only the check, of these presentations, for one service's own page.
    var only: [Presentation]? = nil
    @State private var live = Live.shared
    @State private var store = Store.shared
    /// The last check, kept until the notes change: it lays out every notes slide in the services.
    @State private var result: (findings: [StreamNotes.Finding], total: Int)?
    private struct CheckKey: Equatable { var id: UUID; var modified: Date }

    var body: some View {
        if only != nil { check } else {
            VStack(alignment: .leading, spacing: 10) {
                row("SENDING") { status }
                row("CHECK") { check }
            }
        }
    }

    private var check: some View {
        let notes = only ?? ScriptureWave.serviceReadings()
        let findings = result?.findings ?? [], total = result?.total ?? 0
        let inside = only == nil ? "the services" : "this service"
        return VStack(alignment: .leading, spacing: 8) {
            if result == nil {
                EmptyView()
            } else if total == 0 {
                Text(only == nil ? "The services have no notes slides yet." : "This service has no notes slides yet.").foregroundStyle(Signal.inkSubtle)
            } else if findings.isEmpty {
                Text("All \(total) notes slides in \(inside) can be read on a phone.").foregroundStyle(Signal.success)
            } else {
                Text("\(findings.count) of \(total) notes slides are too long to read on a phone.").foregroundStyle(Signal.warning)
                ForEach(findings) { f in
                    let onScreen = live.slide?.presentationID == f.presentation
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(f.title).font(Signal.sans(13, .semibold)).foregroundStyle(Signal.ink)
                        Text("\(f.words) words" + (f.hidden ? ", so it won't be sent" : "")).foregroundStyle(Signal.inkMuted)
                        if f.splits {
                            Button("Split") {
                                guard DraftExit.allow() else { return }
                                StreamNotes.splitInPlace(slide: f.id, in: f.presentation)
                            }
                            .buttonStyle(.link).disabled(onScreen)
                            .help(onScreen ? "These notes are on screen now. Split them when they aren't." : "Makes this slide into shorter ones under the same heading, for the room too. Undo takes it back.")
                        }
                    }
                }
            }
        }
        .font(Signal.bodySm)
        .onChange(of: notes.map { CheckKey(id: $0.id, modified: $0.modified) }, initial: true) { result = StreamNotes.check(notes) }
    }

    private func row<V: View>(_ title: String, @ViewBuilder _ content: () -> V) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(Signal.label).tracking(12 * 0.09).foregroundStyle(Signal.inkMuted).frame(width: 70, alignment: .leading)
            content()
        }
    }

    @ViewBuilder private var status: some View {
        switch StreamNotes.liveState(for: screen) {
        case .show(let page, let size):
            Text(page.heading + (size < StreamNotes.readable ? ", small: split this slide" : "")).font(Signal.bodySm)
                .foregroundStyle(size < StreamNotes.readable ? Signal.warning : Signal.success)
        case .clear(let why): Text("The panel without words. \(why)").font(Signal.bodySm).foregroundStyle(Signal.inkSubtle)
        case .fault(let why): Text("The panel without words. \(why)").font(Signal.bodySm).foregroundStyle(Signal.warning)
        }
    }
}
