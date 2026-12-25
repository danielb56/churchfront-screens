import SwiftUI

// The small pieces Edit is drawn from: its buttons, a choice of two or three, and the rows of its service list.

/// A button in Edit: plain words in sentence case, outlined, or with no outline when it is `quiet`.
struct EditButton: View {
    var title: String
    var icon: String?
    var height: CGFloat = 34
    var quiet = false
    var on = false
    var action: () -> Void
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    init(_ title: String, icon: String? = nil, height: CGFloat = 34, quiet: Bool = false, on: Bool = false, action: @escaping () -> Void) {
        self.title = title; self.icon = icon; self.height = height; self.quiet = quiet; self.on = on; self.action = action
    }

    var body: some View {
        Button(action: action) {
            EditButtonFace(title: title, icon: icon, height: height, quiet: quiet, on: on, hovering: hovering && enabled)
        }
        .buttonStyle(.plain).opacity(enabled ? 1 : 0.4)
        .accessibilityLabel(title).accessibilityAddTraits(on ? .isSelected : [])
        .onHover { hovering = $0 }
    }
}

/// How an `EditButton` looks, also worn by the menus that sit beside them.
struct EditButtonFace: View {
    var title: String
    var icon: String?
    var height: CGFloat = 34
    var quiet = false
    var on = false
    var hovering = false

    var body: some View {
        HStack(spacing: 7) {
            if let icon { Image(systemName: icon).font(.system(size: 12, weight: .medium)) }
            Text(title).font(Signal.sans(13, .medium)).lineLimit(1).fixedSize()
        }
        .foregroundStyle(on ? Signal.ink : quiet && !hovering ? Signal.inkMuted : Signal.ink)
        .padding(.horizontal, quiet ? 8 : 13).frame(height: height)
        .background(RoundedRectangle(cornerRadius: Signal.rMD).fill(on ? Signal.accentSoft : hovering ? Signal.surfaceRaised : .clear))
        .overlay(RoundedRectangle(cornerRadius: Signal.rMD)
            .strokeBorder(on ? Signal.accent : quiet ? .clear : Signal.lineStrong, lineWidth: on ? 2 : 1))
        .contentShape(Rectangle())
    }
}

/// A choice between a few answers, each a button, with the one that holds lit.
struct EditChoice<T: Hashable>: View {
    var items: [(T, String)]
    var selection: T?
    var pick: (T) -> Void
    var body: some View {
        HStack(spacing: 8) {
            ForEach(items, id: \.0) { value, title in
                EditButton(title, on: selection == value) { if selection != value { pick(value) } }
            }
        }
    }
}

// MARK: The service list

/// A picture's or video's own small picture, in the service list and the column on the right.
struct EditThumb: View {
    var media: MediaRef
    var width: CGFloat = 46
    var radius: CGFloat = 3

    var body: some View {
        ZStack {
            Rectangle().fill(Signal.surfaceRaised)
            if let image = MediaLibrary.shared.thumb(media) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: MediaCheck.isMissing(media) ? "exclamationmark.triangle.fill" : Sidebar.icon(media.kind))
                    .font(.system(size: width / 5)).foregroundStyle(MediaCheck.isMissing(media) ? Signal.warning : Signal.inkSubtle)
            }
        }
        .frame(width: width, height: width * 9 / 16)
        .clipShape(RoundedRectangle(cornerRadius: radius))
        .accessibilityHidden(true)
    }
}

/// A song, reading, picture or video in the service list while editing.
struct EditServiceRow: View {
    enum Mark { case live, next }
    var name: String
    var icon: String
    var media: MediaRef?
    var picked: Bool
    var mark: Mark?
    /// How far through the live one is, when it is a song: "3/12".
    var count: String?

    /// What a video does at its end, in a word or two.
    static func ending(_ m: MediaRef) -> String? {
        guard m.kind == .video else { return nil }
        switch m.endBehavior {
        case .loop: return "Loops"
        case .hold: return "Plays once"
        case .clear: return "Then black"
        case .next: return "Then the next item"
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            if let media, media.kind != .audio { EditThumb(media: media) } else {
                Image(systemName: icon).font(.system(size: 13)).foregroundStyle(ink ?? (picked ? Signal.accent : Signal.inkSubtle)).frame(width: 18)
            }
            Text(name).font(Signal.sans(14, picked ? .bold : .regular)).foregroundStyle(Signal.ink).lineLimit(1)
            Spacer(minLength: 4)
            if mark == .live {
                Text(count ?? (media?.kind == .audio ? "Playing" : ScreenUse.liveWord)).font(Signal.sans(11, .semibold)).foregroundStyle(ScreenUse.liveInk).fixedSize()
            } else if mark == .next {
                Text("Next").font(Signal.sans(11, .semibold)).foregroundStyle(Signal.success).fixedSize()
            } else if let media, let ending = Self.ending(media) {
                Text(ending).font(Signal.sans(12)).foregroundStyle(Signal.inkSubtle).lineLimit(1).fixedSize()
            }
        }
        .frame(height: media == nil || media?.kind == .audio ? 26 : 32)
        .contentShape(Rectangle())
    }

    private var ink: Color? { mark == .live ? ScreenUse.liveInk : mark == .next ? Signal.success : nil }
}

/// Behind a row of the service list: the picked one is filled with a bar at its left, and what is on the screens
/// keeps the red it has everywhere else.
struct EditRowGround: View {
    var picked: Bool
    var live: Bool
    var body: some View {
        RoundedRectangle(cornerRadius: 5).fill(picked ? Signal.accentSoft : live ? ScreenUse.liveInk.opacity(0.16) : .clear)
            .overlay(alignment: .leading) {
                if picked { Rectangle().fill(Signal.accent).frame(width: 3) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .padding(.horizontal, 6)
    }
}
