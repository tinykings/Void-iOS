import SwiftUI

// One screen with adaptive controls, like the webapp: a filter menu (type, Favorites,
// Recommendations, Stream, Deals, Settings), a History/Playlist switch and Search.
struct ContentView: View {
    @EnvironmentObject private var store: LibraryStore
    @State private var list = ListState.playlist
    @State private var filter: MediaType?
    @State private var favoritesOnly = false
    @State private var special: Special?
    @State private var hasHinge = false
    @State private var showSearch = false
    @State private var showSettings = false
    @State private var details: Media?

    enum Special { case stream, deals, recommendations }

    var body: some View {
        MediaBrowser(selection: $details) { geometry in
            Group {
                switch special {
                case .recommendations: RecommendationsView()
                case .stream: StreamView()
                case .deals: DealsView()
                case nil:
                    LibraryView(list: favoritesOnly ? .history : list, filter: filter,
                                favoritesOnly: favoritesOnly)
                }
            }
            .contentMargins(.top, topMargin(in: geometry), for: .scrollContent)
            .safeAreaInset(edge: .bottom, spacing: usesRail(geometry) ? 0 : nil) {
                if !usesRail(geometry) {
                    navigationControls(vertical: false)
                        // Borrow at most 12 points from the bottom safe area, but
                        // never the last 20 points reserved for the home indicator.
                        .padding(.bottom, -min(12, max(0, geometry.safeAreaInsets.bottom - 20)))
                        .frame(maxWidth: .infinity)
                        .background {
                            LinearGradient(
                                stops: [
                                    .init(color: .clear, location: 0),
                                    .init(color: .black.opacity(0.7), location: 0.45),
                                    .init(color: .black.opacity(0.95), location: 1)
                                ],
                                startPoint: .top, endPoint: .bottom
                            )
                            .padding(.top, -64)
                            .padding(.bottom, -geometry.safeAreaInsets.bottom)
                            .allowsHitTesting(false)
                        }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .voidScreen()
        }
        .overlay {
            GeometryReader { geometry in
                if usesRail(geometry) {
                    // Keep the controls below the system indicators and detail close button.
                    navigationControls(vertical: true)
                        .padding(.trailing, 12)
                        .frame(width: geometry.safeAreaInsets.trailing)
                        .padding(.top, 124)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                        .ignoresSafeArea(.container, edges: .trailing)
                }
            }
        }
        .detectHinge($hasHinge)
        .sheet(isPresented: hasHinge ? .constant(false) : $showSearch) { SearchView() }
        .sheet(isPresented: hasHinge ? .constant(false) : $showSettings) { SettingsView() }
        .fullScreenCover(isPresented: hasHinge ? $showSearch : .constant(false)) { SearchView(fullScreen: true) }
        .fullScreenCover(isPresented: hasHinge ? $showSettings : .constant(false)) { SettingsView() }
        .task { await openSearchIfEmpty() }
        .onChange(of: store.showsDeals) { _, visible in
            if special == .deals && !visible { special = nil }
        }
        .onChange(of: store.enabledTypes) { _, types in
            if (special == .stream || special == .recommendations) && !types.contains(.movie) && !types.contains(.tv) { special = nil }
            if let current = filter, !types.contains(current) { filter = nil }
        }
    }

    private func usesRail(_ geometry: GeometryProxy) -> Bool {
        hasHinge && geometry.size.width >= 640 && geometry.safeAreaInsets.trailing >= 76
            && geometry.size.height >= 460
    }

    private func navigationControls(vertical: Bool) -> some View {
        LibraryControls(
            vertical: vertical, list: $list, filter: $filter, favoritesOnly: $favoritesOnly,
            special: $special, showSearch: $showSearch, showSettings: $showSettings,
            enabledTypes: store.enabledTypes, showsDeals: store.showsDeals,
            selection: .init(list: list, filter: filter, favoritesOnly: favoritesOnly,
                             special: special, showSearch: showSearch, showSettings: showSettings)
        )
        .equatable()
    }

    // On an open Duo the status bar moves to the side, leaving the grid
    // flush with the rounded top corners. Let this clearance scroll away.
    private func topMargin(in geometry: GeometryProxy) -> CGFloat {
        guard #available(iOS 27.0, *), geometry.safeAreaInsets.top == 0,
              let radii = geometry.concentricCornerRadii else { return 0 }
        // The grid already sits 16 points in from the sides.
        return max(radii.topLeading, radii.topTrailing) > 0 ? 24 : 0
    }

    // A new library starts on Search. A first sync may still be bringing one in from
    // iCloud, so give it a few seconds before deciding the library is empty.
    private func openSearchIfEmpty() async {
        try? await Task.sleep(for: .milliseconds(500))
        for _ in 0..<16 where store.sync.busy {
            try? await Task.sleep(for: .milliseconds(250))
        }
        let library = store.library
        guard library.list(.playlist).isEmpty, library.list(.history).isEmpty,
              details == nil, !showSettings else { return }
        showSearch = true
    }

}

private extension View {
    // Keep the same presentation across folds so an active search survives resizing.
    @ViewBuilder func detectHinge(_ hasHinge: Binding<Bool>) -> some View {
        if #available(iOS 27.1, *) {
            onHingeChange(isEnabled: !hasHinge.wrappedValue) { _, context in
                if context.hinge != nil { hasHinge.wrappedValue = true }
            }
        } else {
            self
        }
    }
}

// Only navigation inputs should rebuild the menu. Library metadata and sync progress
// publish frequently while loading and must not refresh an already presented menu.
private struct LibraryControls: View, Equatable {
    let vertical: Bool
    @Binding var list: ListState
    @Binding var filter: MediaType?
    @Binding var favoritesOnly: Bool
    @Binding var special: ContentView.Special?
    @Binding var showSearch: Bool
    @Binding var showSettings: Bool
    let enabledTypes: Set<MediaType>
    let showsDeals: Bool
    @Namespace private var segment

    // Snapshot values rather than comparing bindings, which both read the latest state.
    struct Selection: Equatable {
        let list: ListState
        let filter: MediaType?
        let favoritesOnly: Bool
        let special: ContentView.Special?
        let showSearch: Bool
        let showSettings: Bool
    }
    let selection: Selection

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.vertical == rhs.vertical && lhs.selection == rhs.selection && lhs.enabledTypes == rhs.enabledTypes && lhs.showsDeals == rhs.showsDeals
    }

    // MARK: - Navigation

    private var types: [MediaType] { MediaType.allCases.filter(enabledTypes.contains) }
    private var showsStream: Bool { enabledTypes.contains(.movie) || enabledTypes.contains(.tv) }
    private var clearsOnTap: Bool { special != nil || favoritesOnly }

    private var status: String {
        switch special {
        case .recommendations: return "Recommendations · Favorites"
        case .stream: return "Stream · Playlist"
        case .deals: return "Deals · Playlist"
        case nil:
            let mode = favoritesOnly ? "Favorites" : list == .history ? "History" : "Playlist"
            return "\(mode) · \(filter?.label ?? "All")"
        }
    }

    var body: some View {
        Group {
            if #available(iOS 26.0, *) {
                // Keep the label and controls as distinct, coordinated glass surfaces.
                GlassEffectContainer(spacing: 10) {
                    barContent
                }
            } else {
                barContent
            }
        }
        .padding(.horizontal, vertical ? 0 : 12)
    }

    private var barContent: some View {
        VStack(spacing: 10) {
            if !vertical { statusLabel }
            controls
                .frame(maxWidth: vertical ? 64 : 384)
        }
    }

    @ViewBuilder private var statusLabel: some View {
        let label = Text(status.uppercased())
            .font(.voidReadout)
            .foregroundStyle(Color.voidCyan)
            .padding(.horizontal, 14).padding(.vertical, 6)
            .accessibilityHidden(true)

        if #available(iOS 26.0, *) {
            label.glassEffect(.regular, in: Capsule())
        } else {
            label
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(Color.voidCyan.opacity(0.2)))
        }
    }

    private func stack<Content: View>(spacing: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        let layout = vertical ? AnyLayout(VStackLayout(spacing: spacing)) : AnyLayout(HStackLayout(spacing: spacing))
        return layout { content() }
    }

    @ViewBuilder private var controls: some View {
        let bar = stack(spacing: 8) {
            filterButton
            listSwitch
            Button { showSearch = true } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 18, weight: .medium))
                    .frame(width: 48, height: 48)
                    .foregroundStyle(Color.voidSilver)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Search")
        }
        .padding(8)

        if #available(iOS 26.0, *) {
            bar.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 28))
        } else {
            bar
                .background {
                    RoundedRectangle(cornerRadius: 28)
                        .fill(.ultraThinMaterial)
                        .overlay(RoundedRectangle(cornerRadius: 28).fill(Color.voidBackground.opacity(0.6)))
                }
                .overlay(RoundedRectangle(cornerRadius: 28).stroke(Color.voidBorder))
                .shadow(color: .voidShadow, radius: 20, y: 8)
        }
    }

    private var filterIcon: String {
        switch special {
        case .recommendations: return "sparkles"
        case .stream: return "antenna.radiowaves.left.and.right"
        case .deals: return "tag"
        case nil:
            if favoritesOnly { return "heart.fill" }
            switch filter {
            case .movie: return "film"
            case .tv: return "tv"
            case .game: return "gamecontroller"
            case nil: return "slider.horizontal.3"
            }
        }
    }

    private var filterLabel: some View {
        let active = clearsOnTap || filter != nil
        return Image(systemName: filterIcon)
            .font(.system(size: 18, weight: .medium))
            .frame(width: 48, height: 48)
            .foregroundStyle(active ? Color.voidCyan : Color.voidSilver)
            .background(active ? Color.voidCyan.opacity(0.12) : .clear, in: Circle())
            .contentShape(Circle())
    }

    // While a special view or Favorites is showing, the button clears it; otherwise it
    // opens the menu.
    @ViewBuilder private var filterButton: some View {
        if clearsOnTap {
            Button { change { special = nil; favoritesOnly = false } } label: { filterLabel }
                .buttonStyle(.plain)
                .accessibilityLabel(special == .recommendations ? "Clear Recommendations view" : special == .stream ? "Clear Stream view" : special == .deals ? "Clear Deals view" : "Clear Favorites view")
        } else {
            Menu {
                if types.count > 1 {
                    Picker("Type", selection: Binding(get: { filter }, set: { value in change { filter = value } })) {
                        Label("All", systemImage: "square.grid.2x2").tag(MediaType?.none)
                        ForEach(types, id: \.self) { type in
                            Label(type.label, systemImage: icon(for: type)).tag(Optional(type))
                        }
                    }
                    .pickerStyle(.inline)
                }
                Section {
                    Button { change { favoritesOnly = true } } label: { Label("Favorites", systemImage: "heart") }
                    if showsStream {
                        Button { change { special = .recommendations } } label: { Label("Recommendations", systemImage: "sparkles") }
                    }
                }
                if showsStream || showsDeals {
                    Section {
                        if showsStream {
                            Button { change { special = .stream } } label: { Label("Stream", systemImage: "antenna.radiowaves.left.and.right") }
                        }
                        if showsDeals {
                            Button { change { special = .deals } } label: { Label("Deals", systemImage: "tag") }
                        }
                    }
                }
                Section {
                    Button { showSettings = true } label: { Label("Settings", systemImage: "gearshape") }
                }
            } label: { filterLabel }
            .menuOrder(.fixed)
            .accessibilityLabel("Filter: \(filter?.label ?? "All")")
        }
    }

    private var listSwitch: some View {
        stack(spacing: 0) {
            listButton(.history, systemImage: "clock.arrow.circlepath", label: "History")
            listButton(.playlist, systemImage: "bookmark", label: "Playlist")
        }
        .padding(vertical ? 2 : 4)
        .background(Color.voidWell, in: Capsule())
        .overlay(Capsule().stroke(Color.voidBorder))
    }

    private func listButton(_ target: ListState, systemImage: String, label: String) -> some View {
        let selected = special == nil && !favoritesOnly && list == target
        return Button {
            change { special = nil; favoritesOnly = false; list = target }
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .medium))
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(selected ? Color.voidCyan : Color.voidSilver)
                .background {
                    if selected {
                        Capsule().fill(Color.voidCyan.opacity(0.15))
                            .matchedGeometryEffect(id: "selected", in: segment)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func icon(for type: MediaType) -> String {
        switch type {
        case .movie: "film"
        case .tv: "tv"
        case .game: "gamecontroller"
        }
    }

    private func change(_ update: () -> Void) {
        withAnimation(.easeOut(duration: 0.25)) { update() }
    }
}
