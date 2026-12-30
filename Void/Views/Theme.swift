import SwiftUI

// DESIGN.md from the webapp: a dark ground, a cyan accent, compact and quiet. Dark is
// the webapp's palette; light keeps the same feel with a deeper cyan that reads on white.
extension Color {
    static let voidBackground = adaptive(light: 0xF4F6F9, dark: 0x0F1115)
    static let voidSurface = adaptive(light: 0xFFFFFF, dark: 0x1A1D23)
    static let voidCyan = adaptive(light: 0x0891B2, dark: 0x22D3EE)
    static let voidSilver = adaptive(light: 0x64748B, dark: 0x94A3B8)
    // Things already watched or played (History), set apart from the cyan Playlist.
    static let voidHistory = adaptive(light: 0x059669, dark: 0x34D399)
    // Search's trending titles that aren't out yet.
    static let voidAmber = adaptive(light: 0xD97706, dark: 0xFBBF24)
    static let voidBorder = adaptive(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.1, darkAlpha: 0.1)
    // Text and icons on a cyan fill.
    static let voidOnAccent = adaptive(light: 0xFFFFFF, dark: 0x0F1115)
    // A recessed track, like the History/Playlist switch.
    static let voidWell = adaptive(light: 0x000000, dark: 0x000000, lightAlpha: 0.05, darkAlpha: 0.2)
    static let voidShadow = adaptive(light: 0x000000, dark: 0x000000, lightAlpha: 0.12, darkAlpha: 0.35)

    private static func adaptive(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
        func color(_ hex: UInt32, _ alpha: CGFloat) -> UIColor {
            UIColor(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
        }
        return Color(UIColor { $0.userInterfaceStyle == .dark ? color(dark, darkAlpha) : color(light, lightAlpha) })
    }
}

extension Font {
    // Mono uppercase labels and readouts.
    static let voidLabel = Font.system(size: 11, weight: .bold, design: .monospaced)
    static let voidReadout = Font.system(size: 12, weight: .semibold, design: .monospaced)
}

// Preferences kept on this device only, not synced.
enum DisplaySettings {
    static let showStreamingProvidersKey = "showStreamingProviders"
    static let showGamePricesKey = "showGamePrices"
    static let showTitlesKey = "showPosterTitles"
    // Posters only, until turned on in Settings.
    static let showTitlesDefault = false
}

// Screens pushed from any tab.
enum Route: Hashable {
    case media(Media)
    case person(id: Int, name: String)
    case season(showID: Int, showTitle: String, season: SeasonSummary)
}

// Keep the browsing stack in place as the Duo opens, closes or enters Split View.
struct MediaBrowser<Content: View>: View {
    @Binding var selection: Media?
    var pushWhenCompact = false
    @ViewBuilder let content: (GeometryProxy) -> Content
    @State private var path: [Route] = []

    var body: some View {
        GeometryReader { geometry in
            // Leave room for two poster columns and the details action row.
            let gap = dividerWidth(in: geometry)
            let paneWidth = (geometry.size.width - gap) / 2
            let wide = paneWidth >= 320
            let compactSelection = Binding<Media?>(
                get: { wide ? nil : selection },
                set: { if !wide { selection = $0 } }
            )
            HStack(spacing: 0) {
                NavigationStack {
                    content(geometry)
                        .environment(\.openDetails, OpenDetailsAction(selected: wide ? selection?.key : nil) { selection = $0 })
                        .navigationDestination(item: pushWhenCompact ? compactSelection : .constant(nil)) {
                            DetailsView(seed: $0)
                        }
                        .voidRoutes()
                }
                if wide, let selection {
                    Color.voidBorder.frame(width: gap)
                    detailStack(selection, inline: true)
                        .frame(width: paneWidth)
                }
            }
            .sheet(item: pushWhenCompact ? .constant(nil) : compactSelection) { media in
                detailStack(media, inline: false)
                    .presentationDragIndicator(.visible)
            }
        }
        .onChange(of: selection?.key) { path = [] }
    }

    // A partially folded display can reserve a strip along the center of the window.
    private func dividerWidth(in geometry: GeometryProxy) -> CGFloat {
        #if !VOID_NO_HINGE_SDK
        if #available(iOS 27.1, *),
           let division = geometry.reservedRegions(kind: .division).first(where: {
               $0.frame.height > $0.frame.width && $0.frame.minX <= geometry.size.width / 2
                   && $0.frame.maxX >= geometry.size.width / 2
           }) {
            return max(1, division.frame.width)
        }
        #endif
        return 1
    }

    private func detailStack(_ media: Media, inline: Bool) -> some View {
        NavigationStack(path: $path) {
            DetailsView(seed: media)
                .id(media.key)
                .toolbar(inline ? .visible : .hidden, for: .navigationBar)
                .toolbar {
                    if inline {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Close details", systemImage: "xmark") { selection = nil }
                        }
                    }
                }
                .voidRoutes()
        }
    }
}

// Browsing surfaces own the selection. Links deeper in details push on its stack.
struct OpenDetailsAction {
    let selected: MediaKey?
    let open: (Media) -> Void
    func callAsFunction(_ media: Media) { open(media) }
}

private struct OpenDetailsKey: EnvironmentKey {
    static let defaultValue: OpenDetailsAction? = nil
}

extension EnvironmentValues {
    var openDetails: OpenDetailsAction? {
        get { self[OpenDetailsKey.self] }
        set { self[OpenDetailsKey.self] = newValue }
    }
}

// Route a title through the nearest browser or navigation stack.
struct MediaLink<Label: View>: View {
    let media: Media
    @ViewBuilder let label: () -> Label
    @Environment(\.openDetails) private var openDetails

    var body: some View {
        if let openDetails {
            let selected = openDetails.selected == media.key
            Button { openDetails(media) } label: { label().contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .overlay {
                    if selected {
                        RoundedRectangle(cornerRadius: 13)
                            .stroke(Color.voidCyan, lineWidth: 2)
                            .padding(-3)
                            .allowsHitTesting(false)
                    }
                }
        } else {
            NavigationLink(value: Route.media(media), label: label)
        }
    }
}

extension View {
    func voidRoutes() -> some View {
        navigationDestination(for: Route.self) { route in
            switch route {
            case .media(let media): DetailsView(seed: media)
            case .person(let id, let name): PersonView(id: id, name: name)
            case .season(let showID, let showTitle, let season): SeasonView(showID: showID, showTitle: showTitle, season: season)
            }
        }
    }

    func voidScreen() -> some View {
        scrollContentBackground(.hidden)
            .background(Color.voidBackground.ignoresSafeArea())
            .toolbarBackground(Color.voidBackground, for: .navigationBar, .tabBar)
    }
}

// Takes exactly the size it's offered and crops the image to it, so a cover that isn't
// 2:3 (many game covers) can't spill into its neighbors.
struct PosterImage: View {
    var path: String?
    var size = "w342"
    var saved = false
    @State private var cover: (url: URL, image: UIImage)?

    private var placeholder: some View {
        Image(systemName: "film").foregroundStyle(Color.voidSilver.opacity(0.4))
    }

    var body: some View {
        Color.voidSurface
            .overlay {
                let url = ImageURL.make(path, size: size)
                if size == "w342" || size == "w92", let url {
                    Group {
                        if let cover, cover.url == url {
                            Image(uiImage: cover.image).resizable().scaledToFill()
                        } else {
                            placeholder
                        }
                    }
                    .task(id: url) {
                        guard let image = await PosterCache.shared.image(for: url, save: saved),
                              !Task.isCancelled else { return }
                        cover = (url, image)
                    }
                } else {
                    AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.2))) { phase in
                        switch phase {
                        case .success(let image): image.resizable().scaledToFill()
                        default: placeholder
                        }
                    }
                }
            }
            .clipped()
    }
}

// Calendar dates shown as "Nov 20" or "Nov 20, 2027".
enum DateText {
    static func short(_ value: String?) -> String? {
        guard let value, let date = LibraryRules.localDay(String(value.prefix(10))) else { return nil }
        let sameYear = Calendar.current.component(.year, from: date) == Calendar.current.component(.year, from: Date())
        return date.formatted(sameYear ? .dateTime.month(.abbreviated).day() : .dateTime.month(.abbreviated).day().year())
    }

    // "Today", "Tomorrow", "In 5 days"; "Yesterday" and "2 days ago" just after.
    static func countdown(_ days: Int) -> String {
        switch days {
        case 0: "Today"
        case 1: "Tomorrow"
        case -1: "Yesterday"
        case ..<0: "\(-days) days ago"
        default: "In \(days) days"
        }
    }

    // Days from today to a calendar date; negative in the past.
    static func days(until value: String?) -> Int? {
        guard let value, let date = LibraryRules.localDay(String(value.prefix(10))) else { return nil }
        return Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: date).day
    }
}
