import SwiftUI

/// The picture of what NEXT puts up: a slide, a picture or a video's still. A sound has a wave instead.
struct NextPicture: View {
    var next: Live.Stop?
    var live = Live.shared
    var store = Store.shared

    var body: some View {
        switch next {
        case .slide(let cue)?:
            if let ps = live.comingSlide(cue), let p = store.presentation(cue.presentationID) {
                CanvasFit(transparent: true) { SlideCanvas(slide: ps.slide, theme: store.theme(for: p), showsSlideMedia: true) }.environment(\.isThumbnail, true)
            } else {
                Brand.well
            }
        case .media(let m, _)?:
            if MediaThumb.shows(m.kind) {
                CanvasFit(transparent: true) { SlideMediaStill(media: m).environment(\.isThumbnail, true) }
            } else {
                Brand.well.overlay(Image(systemName: "waveform").font(.system(size: 28)).foregroundStyle(Signal.inkSubtle))
            }
        case nil:
            Brand.well
        }
    }
}

/// What NEXT and Space put up, small, under the screens in Show mode. There only while something comes next.
struct NextUp: View {
    var live = Live.shared

    /// Its name, and which part of it comes on.
    @MainActor static func words(_ next: Live.Stop, _ live: Live = .shared) -> (name: String, part: String) {
        switch next {
        case .slide(let cue):
            guard let p = live.presentation(for: cue), let ps = live.comingSlide(cue) else { return ("", "") }
            let count = p.ordered().count
            // A verse alone is already named by its presentation.
            let label = ps.caption == "Slide \(cue.index + 1)" || (count == 1 && p.name.contains(ps.caption)) ? "" : ps.caption
            return (p.name, [label, count > 1 ? "\(label.isEmpty ? "Slide" : "slide") \(cue.index + 1) of \(count)" : ""].filter { !$0.isEmpty }.joined(separator: ", "))
        case .media(let m, let at):
            return (live.name(m, at: at), m.kind == .video ? "Video" : m.kind == .audio ? "Sound" : m.kind == .image ? "Picture" : "")
        }
    }

    var body: some View {
        if let next = live.nextPress {
            let words = Self.words(next)
            HStack(alignment: .top, spacing: 12) {
                NextPicture(next: next)
                    .aspectRatio(16 / 9, contentMode: .fit).frame(width: 148)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(Brand.line, lineWidth: 1))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Next").font(Signal.sans(12, .semibold)).foregroundStyle(Signal.preview)
                    Text(words.name).font(Signal.sans(14, .semibold)).foregroundStyle(Signal.ink).lineLimit(2)
                    if !words.part.isEmpty { Text(words.part).font(Signal.sans(12)).foregroundStyle(Signal.inkMuted).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .overlay(alignment: .top) { Hairline() }
            .help("Next or Space puts this up. Click a song or reading in the list to have that next.")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Next: \(words.name)" + (words.part.isEmpty ? "" : ", \(words.part)"))
        }
    }
}

/// Returns to what was on before, a slide where it was up to. In the top bar only while there is something to return to.
struct BackButton: View {
    /// The words beside the arrow, where there is room for them.
    var words = true
    var live = Live.shared

    var body: some View {
        if let was = live.backTo {
            let name = live.name(of: was)
            Button { live.goBack() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.uturn.backward").font(.system(size: 10, weight: .semibold))
                    if words { Text("Back to \(name)").font(Signal.sans(12, .semibold)).lineLimit(1).truncationMode(.tail) }
                }
                .foregroundStyle(Signal.ink)
                .padding(.horizontal, 10).frame(height: 28).frame(maxWidth: words ? 190 : nil)
                .overlay(RoundedRectangle(cornerRadius: Signal.rSM).stroke(Signal.lineStrong, lineWidth: 1))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).fixedSize()
            .help("Back to \(name)").accessibilityLabel("Back to \(name)")
        }
    }
}
