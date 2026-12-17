import SwiftUI

enum AddToService: Equatable {
    case pick(ServiceAdd), scripture, files
}

struct EditToolbar: View {
    var ui = UIState.shared
    var store = Store.shared

    var body: some View {
        let service = store.playlist(ui.playlistID) ?? store.currentPlaylist
        HStack(spacing: 16) {
            ModeSwitch().padding(.leading, 76).fixedSize()
            Hairline(vertical: true).frame(height: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(service?.name ?? "No service").font(Signal.sans(14, .semibold)).lineLimit(1)
                if let date = service?.date {
                    Text(ServiceHeader.dateText(date)).font(Signal.sans(11)).foregroundStyle(Signal.inkMuted)
                }
            }
            Spacer(minLength: 0)
            Menu {
                if service != nil {
                    Button("Song…", systemImage: "music.note") { request(.pick(.song)) }
                    Button("Scripture…", systemImage: "book") { request(.scripture) }
                    Button("Pictures and video…", systemImage: "photo") { request(.pick(.media)) }
                    Button("Slides…", systemImage: "rectangle.on.rectangle") { request(.pick(.slides)) }
                    Divider()
                    Menu("More") {
                        Button("Header…") { request(.pick(.header)) }
                        Button("Empty slot…") { request(.pick(.placeholder)) }
                        Button("Import files…") { request(.files) }
                        Button("New service") { NewItems.playlist() }
                    }
                } else { Button("New service") { NewItems.playlist() } }
            } label: {
                Label("Add to service", systemImage: "plus").font(Signal.sans(13, .semibold))
                    .foregroundStyle(.white).padding(.horizontal, 12).frame(height: 30)
                    .background(RoundedRectangle(cornerRadius: Signal.rSM).fill(Signal.action))
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Add to service")
            Button { ui.toggleBrowser(.media) } label: {
                Label("Media", systemImage: "photo").font(Signal.sans(13, .semibold))
                    .foregroundStyle(ui.simpleMediaOpen ? Signal.accent : Signal.ink)
            }.help("Media (Command Option 2)").fixedSize()
            Hairline(vertical: true).frame(height: 18)
            icon("arrow.uturn.backward", "Undo", StandardEdit.undo)
            icon("arrow.uturn.forward", "Redo", StandardEdit.redo)
            icon("magnifyingglass", "Find in Library", StandardEdit.find)
            SettingsLink { Image(systemName: "slider.horizontal.3") }
                .help("Settings").accessibilityLabel("Settings")
        }
        .buttonStyle(.plain).padding(.trailing, 16).frame(height: 48)
        .background { ZStack { Signal.chrome; TitleBarArea() } }
    }

    private func request(_ action: AddToService) {
        ui.sidebar = .playlists
        if ui.sidebar == .playlists { ui.serviceRequest = action }
    }

    private func icon(_ symbol: String, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 22, height: 26).contentShape(Rectangle())
        }.help(name).accessibilityLabel(name)
    }
}
