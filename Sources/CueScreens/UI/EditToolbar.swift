import SwiftUI

/// What the list on the left is asked to add. It asks for a name, opens the sheet that makes the thing, or opens
/// the column on the right on the right list.
enum AddToService: Equatable {
    case pick(ServiceAdd), scripture, files, new(PresentationKind)
}

/// Edit's top bar: the modes, the service being worked on, the next week's, and what Undo takes back in words.
struct EditToolbar: View {
    @Bindable var ui = UIState.shared
    var store = Store.shared

    var body: some View {
        let service = store.playlist(ui.playlistID) ?? store.currentPlaylist
        HStack(spacing: 14) {
            ModeSwitch().padding(.leading, 76).fixedSize()
            Button { ui.servicesOpen.toggle() } label: { ServiceName(service: service) }
                .help("Services (Command Option 0)").accessibilityLabel("Services")
                .popover(isPresented: $ui.servicesOpen, arrowEdge: .bottom) { ServicesList(current: service?.id) }
                .layoutPriority(1)
            if let service {
                EditButton("Start next week", icon: "calendar", height: 34) { ui.nextWeek = service.id }
                    .help("Start next week’s service").fixedSize()
            }
            Spacer(minLength: 0)
            UndoButton()
            Button(action: StandardEdit.redo) { symbol("arrow.uturn.forward") }
                .help(redoName).accessibilityLabel(redoName)
            SettingsLink { symbol("slider.horizontal.3") }
                .help("Settings").accessibilityLabel("Settings")
        }
        .buttonStyle(.plain).padding(.trailing, 14).frame(height: 52)
        .background { ZStack { Signal.chrome; TitleBarArea() } }
    }

    private var redoName: String {
        _ = store.undoTurn
        let words = store.redoWords ?? ""
        return words.isEmpty ? "Redo" : "Redo: \(words)"
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 14, weight: .medium)).foregroundStyle(Signal.inkMuted)
            .frame(width: 28, height: 30).contentShape(Rectangle())
    }
}

/// The service's name and date, drawn as the button that opens the list of services.
private struct ServiceName: View {
    var service: Playlist?
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Text(service?.name ?? "No service").font(Signal.sans(14, .semibold)).foregroundStyle(Signal.ink).lineLimit(1)
            if let date = service?.date {
                Text(ServiceHeader.dateText(date)).font(Signal.sans(12)).foregroundStyle(Signal.inkMuted).lineLimit(1).fixedSize()
            }
            Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(Signal.inkSubtle)
        }
        .padding(.horizontal, 12).frame(height: 34)
        .background(RoundedRectangle(cornerRadius: Signal.rMD).fill(hovering ? Signal.surfaceRaised : Signal.surfaceHeader))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}

/// Undo with what it takes back beside it: "Undo: removed a song". Just "Undo" when there is no good name for it.
struct UndoButton: View {
    var store = Store.shared

    /// The words on the button. While words are being typed that wait for Save, Undo is the box's own.
    static func title(_ words: String?) -> String {
        guard let words, !words.isEmpty else { return "Undo" }
        return "Undo: \(words)"
    }

    var body: some View {
        let _ = (store.undoTurn, store.heldSlides)
        let typing = StandardEdit.textResponder?.undoManager?.canUndo == true && store.heldSlides != nil
        let words = typing ? "typing" : store.undoWords
        Button(action: StandardEdit.undo) {
            HStack(spacing: 7) {
                Image(systemName: "arrow.uturn.backward").font(.system(size: 14, weight: .medium))
                Text(Self.title(words)).font(Signal.sans(13)).lineLimit(1)
            }
            .foregroundStyle(words == nil ? Signal.inkSubtle : Signal.ink)
            .frame(height: 30).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("Undo (Command Z)").accessibilityLabel(Self.title(words))
    }
}

/// The list of services under the service's name: open one, make a new one, or sort them into folders.
struct ServicesList: View {
    var current: UUID?
    var ui = UIState.shared
    var store = Store.shared
    @State private var deleting: Playlist?

    var body: some View {
        VStack(spacing: 0) {
            PlaylistBin(current: current, pick: open, delete: { deleting = $0 }, inMenu: true)
            Hairline()
            HStack {
                EditButton("New service", icon: "plus", height: 30) { ui.servicesOpen = false; NewItems.playlist() }
                Spacer()
            }
            .padding(10)
        }
        .frame(width: 360)
        .background(Signal.surface)
        .confirmationDialog("Delete \(deleting?.name ?? "this service")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete service", role: .destructive) {
                if let pl = deleting { delete(pl) }
                deleting = nil
            }
        } message: { Text("Its songs and slides stay in your library.") }
    }

    private func open(_ id: UUID) {
        guard ui.allows(.switchPlaylist), DraftExit.allow() else { return }
        ui.playlistID = id
        ui.itemIndex = nil
        ui.addTarget = nil
        ui.sidebar = .playlists
        ui.servicesOpen = false
    }

    private func delete(_ pl: Playlist) {
        guard ui.allows(.editLibrary), ui.playlistID != pl.id || DraftExit.allow() else { return }
        store.editShow { $0.playlists.removeAll { $0.id == pl.id } }
        if ui.playlistID == pl.id { ui.playlistID = store.currentPlaylist?.id; ui.itemIndex = nil; ui.presentationID = nil; ui.addTarget = nil }
    }
}
