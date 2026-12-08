import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase
    var storeDegraded: Bool
    @State private var tab: AppTab = .home

    var body: some View {
        ZStack {
            tabView(for: .home) { HomeView(storeDegraded: storeDegraded, tab: $tab) }
            tabView(for: .people) { PeopleFlow() }
            tabView(for: .testimonies) { TestimonyFlow() }
            tabView(for: .chat) { ChatView() }
            tabView(for: .forum) { ForumView() }
            tabView(for: .live) { LiveSpaceView() }
            tabView(for: .cinema) { CinemaView() }
            tabView(for: .messe) { MesseView() }
            tabView(for: .account) { AccountView() }
        }
        .safeAreaInset(edge: .bottom, spacing: 8) {
            TabBar(selection: $tab)
                .padding(.horizontal, 12)
                .padding(.bottom, 4)
        }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 8) {
                MusicToggle()
                MBCMenu()
            }
            .padding(.top, 6)
            .padding(.trailing, 12)
        }
        .overlay(alignment: .bottom) {
            if let message = app.toast {
                Text(message)
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(MemoriaTheme.accentInk(scheme))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .frame(maxWidth: 560)
                    .background(MemoriaTheme.accent(scheme), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(.horizontal, 16)
                    .padding(.bottom, 108)
                    .transition(.opacity)
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: app.toast)
        .tint(MemoriaTheme.accent(scheme))
        .fullScreenCover(isPresented: Binding(
            get: { app.requestNewPerson },
            set: { app.requestNewPerson = $0 }
        )) {
            PersonFormView(personID: nil) { saved in
                app.requestNewPerson = false
                app.requestedPersonID = saved
                tab = .people
            }
        }
        .task { await app.boot() }
        .onChange(of: scenePhase) { _, phase in
            HallMusic.shared.foreground = phase == .active
            HallMusic.shared.refresh()
            if phase == .active {
                Task { await app.refreshRemote() }
            }
        }
        .onChange(of: app.requestedTab) { _, newValue in
            if let newValue {
                tab = newValue
                app.requestedTab = nil
            }
        }
        .onChange(of: tab) { _, _ in syncDirectMusic() }
        .onChange(of: app.focusedLiveID) { _, _ in syncDirectMusic() }
        .onChange(of: app.lives.count) { _, _ in syncDirectMusic() }
    }

    private func syncDirectMusic() {
        let current = app.lives.first { $0.id == app.focusedLiveID } ?? app.lives.first
        HallMusic.shared.live = tab == .live && current?.videoID != nil
        HallMusic.shared.refresh()
    }

    private func tabView<Content: View>(for item: AppTab, @ViewBuilder content: () -> Content) -> some View {
        content()
            .opacity(tab == item ? 1 : 0)
            .allowsHitTesting(tab == item)
            .accessibilityHidden(tab != item)
            .zIndex(tab == item ? 1 : 0)
    }
}

struct TabBar: View {
    @Environment(\.colorScheme) private var scheme
    @Binding var selection: AppTab

    var body: some View {
        HStack(spacing: 2) {
            ForEach(AppTab.allCases.filter { $0 != .cinema && $0 != .messe }) { item in
                Button {
                    selection = item
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 16, weight: .semibold))
                        Text(item.title)
                            .font(.system(size: 10, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    .foregroundStyle(selection == item ? MemoriaTheme.accentInk(scheme) : MemoriaTheme.ink(scheme))
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 52)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(selection == item ? MemoriaTheme.accent(scheme) : .clear)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(selection == item ? .isSelected : [])
            }
        }
        .padding(6)
        .background(MemoriaTheme.card(scheme), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .stroke(MemoriaTheme.line(scheme), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.16), radius: 14, y: 8)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}
