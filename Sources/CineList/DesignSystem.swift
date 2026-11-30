import SwiftUI
import AppKit
import CineCore

enum Palette {
    static let accent = dynamic("accent", dark: 0xF49984, light: 0x972F23)
    static let buttonFill = dynamic("buttonFill", dark: 0xA74637, light: 0x962F22)
    static let background = dynamic("background", dark: 0x191A1C, light: 0xF5F3EF)
    static let sidebar = dynamic("sidebar", dark: 0x222326, light: 0xEBE8E2)
    static let surface = dynamic("surface", dark: 0x222326, light: 0xFCFBF8)
    static let raised = dynamic("raised", dark: 0x303134, light: 0xE9E6E0)
    static let border = dynamic("border", dark: 0x3C3D40, light: 0xD8D4CD)
    static let secondary = dynamic("secondary", dark: 0xAEAFB1, light: 0x5E5D59)
    static let tmdb = dynamic("tmdb", dark: 0x83C6B5, light: 0x25655A)
    static let success = dynamic("success", dark: 0x8CC2A1, light: 0x366D4C)
    static let error = dynamic("error", dark: 0xFF958D, light: 0xAB2C27)
    static func badge(_ name: String) -> Color {
        switch name { case "teal": Color(red: 0.40, green: 0.71, blue: 0.65); case "blue": Color(red: 0.43, green: 0.62, blue: 0.82); case "purple": Color(red: 0.65, green: 0.52, blue: 0.80); case "rose": Color(red: 0.83, green: 0.48, blue: 0.52); default: accent }
    }
    static func dynamic(_ name: String, dark: UInt32, light: UInt32) -> Color {
        func color(_ n: UInt32) -> NSColor { NSColor(srgbRed: CGFloat((n >> 16) & 255) / 255, green: CGFloat((n >> 8) & 255) / 255, blue: CGFloat(n & 255) / 255, alpha: 1) }
        return Color(nsColor: NSColor(name: NSColor.Name(name)) { appearance in appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? color(dark) : color(light) })
    }
}
struct SurfaceModifier: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(17).background(Palette.surface, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 0.5))
    }
}
extension View {
    func panel() -> some View { modifier(SurfaceModifier()) }
    func secondaryText() -> some View { foregroundStyle(Palette.secondary) }
}
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .semibold)).padding(.horizontal, 12).padding(.vertical, 8)
            .foregroundStyle(.white).background(Palette.buttonFill.opacity(configuration.isPressed ? 0.76 : 1), in: RoundedRectangle(cornerRadius: 5))
            .opacity(enabled ? 1 : 0.4)
    }
}
struct Pill: View {
    var text: String
    var icon: String? = nil
    var color: Color = Palette.secondary
    var body: some View {
        HStack(spacing: 5) { if let icon { Image(systemName: icon) }; Text(text).lineLimit(1) }
            .font(.system(size: 11, weight: .medium)).foregroundStyle(color).padding(.horizontal, 9).padding(.vertical, 5)
            .background(color.opacity(0.10), in: Capsule())
    }
}
struct EmptyState: View {
    var icon = "film"
    var title: String
    var detail: String
    var action: String? = nil
    var perform: () -> Void = {}
    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            Image(systemName: icon).font(.system(size: 24, weight: .regular)).foregroundStyle(Palette.accent)
                .frame(width: 38, height: 38).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 9) {
                Text(title).font(.title3.weight(.semibold))
                Text(detail).font(.callout).secondaryText().fixedSize(horizontal: false, vertical: true).frame(maxWidth: 420, alignment: .leading)
                if let action { Button(action, action: perform).buttonStyle(PrimaryButtonStyle()).padding(.top, 5) }
            }
        }.padding(28).frame(maxWidth: .infinity, minHeight: 190)
    }
}
struct SectionHeading: View {
    var title: String
    var subtitle: String? = nil
    var action: String? = nil
    var perform: () -> Void = {}
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 5) { Text(title).font(.system(size: 18, weight: .semibold)).accessibilityAddTraits(.isHeader); if let subtitle { Text(subtitle).font(.callout).secondaryText() } }
            Spacer(minLength: 12)
            if let action { Button(action, action: perform).buttonStyle(.plain).font(.callout).foregroundStyle(Palette.accent) }
        }
    }
}
struct PosterView: View {
    var movie: Movie
    var directory: URL
    var pixelSize = 600
    @State private var image: NSImage?
    @State private var visible = false
    @State private var imageTask: Task<Void, Never>?
    private var imageKey: String { "\(directory.path)|\(movie.poster ?? "")|\(movie.remotePoster ?? "")|\(pixelSize)" }
    var body: some View {
        Rectangle().fill(Palette.raised).aspectRatio(2 / 3, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    if let image { Image(nsImage: image).resizable().scaledToFill().frame(width: proxy.size.width, height: proxy.size.height).clipped() }
                    else {
                        VStack(spacing: 14) {
                            Image(systemName: "film").font(.system(size: 32, weight: .ultraLight))
                            Text(movie.title).font(.system(size: 14, weight: .medium, design: .serif)).multilineTextAlignment(.center).lineLimit(4)
                        }.foregroundStyle(Palette.secondary).padding(18).frame(width: proxy.size.width, height: proxy.size.height)
                    }
                }
            }.clipShape(RoundedRectangle(cornerRadius: 5))
            .accessibilityLabel(localized("Постер: \(movie.title)"))
            .onAppear { visible = true; reloadImage() }
            .onDisappear { visible = false; imageTask?.cancel(); imageTask = nil; image = nil }
            .onChange(of: imageKey) { _, _ in if visible { reloadImage() } }
    }
    @MainActor private func reloadImage() {
        imageTask?.cancel()
        let destinationDirectory = directory
        let localPath = movie.poster.map { destinationDirectory.appendingPathComponent($0) }
        let remotePath = movie.remotePoster, pixels = pixelSize
        imageTask = Task { @MainActor in
            let thumbnail = await PosterCache.shared.image(local: localPath, remote: remotePath, directory: destinationDirectory, pixelSize: pixels)
            guard !Task.isCancelled else { return }
            if let thumbnail { image = NSImage(cgImage: thumbnail.image, size: .zero) } else { image = nil }
        }
    }
}
struct MovieCard: View {
    @EnvironmentObject var store: AppStore
    var movie: Movie
    var isSelected: Bool?
    var activate: () -> Void
    @State private var hovered = false
    var body: some View {
        Button(action: activate) {
            VStack(alignment: .leading, spacing: 7) {
                PosterView(movie: movie, directory: store.directory)
                    .overlay(alignment: .topTrailing) {
                        if movie.favorite {
                            Image(systemName: "heart.fill").font(.system(size: 10)).padding(6)
                                .foregroundStyle(.white).background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 4)).padding(7)
                        }
                    }
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(hovered || isSelected == true ? Palette.accent : .clear, lineWidth: 1.5))
                    .overlay(alignment: .topLeading) {
                        if let isSelected {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(isSelected ? Palette.accent : Palette.secondary)
                                .frame(width: 30, height: 30)
                                .background(Palette.surface, in: Circle())
                                .padding(7)
                                .accessibilityHidden(true)
                        }
                    }
                Text(movie.title).font(.system(size: 13, weight: .semibold)).lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading).foregroundStyle(.primary)
                Text([movie.year.map(String.init), movie.runtime.map { localized("\($0) мин") }].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).secondaryText().lineLimit(1)
                HStack(spacing: 6) {
                    RatingBadge(rating: movie.rating, compact: true)
                    if movie.tmdbID != nil || movie.tmdbRating != nil { TMDBRatingBadge(rating: movie.tmdbRating, compact: true) }
                }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hovered = $0 }.help(movie.title)
            .accessibilityAddTraits(isSelected == true ? [.isSelected] : [])
            .contextMenu {
                if isSelected == nil {
                    Button(localized("Добавить просмотр"), systemImage: "play.circle") { store.addWatch(movie.id) }
                    Button(movie.favorite ? localized("Убрать из избранного") : localized("В избранное"), systemImage: "heart") { store.toggleFavorite(movie.id) }
                    Button(localized("Изменить очередь"), systemImage: "bookmark") { store.toggleQueue(movie.id) }
                    Button(localized("Редактировать"), systemImage: "pencil") { store.sheet = .movie(movie) }
                }
            }
    }
}
struct MovieGrid: View {
    @EnvironmentObject var store: AppStore
    var movies: [Movie]
    var selection: Set<UUID>?
    var activate: (UUID) -> Void
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: CGFloat(store.archive.settings.cardSize), maximum: CGFloat(store.archive.settings.cardSize) * 1.25), spacing: 18, alignment: .top)], alignment: .leading, spacing: 24) {
            ForEach(movies) { movie in
                MovieCard(movie: movie, isSelected: selection?.contains(movie.id)) { activate(movie.id) }
            }
        }
    }
}
struct FormShell<Content: View>: View {
    @EnvironmentObject var store: AppStore
    var title: String
    var subtitle: String
    var saveTitle = localized("Сохранить")
    var canSave = true
    var dirty = true
    var save: () -> Void
    @ViewBuilder var content: () -> Content
    @Environment(\.dismiss) private var dismiss
    @State private var discard = false
    var body: some View {
        VStack(spacing: 0) {
            HStack { VStack(alignment: .leading, spacing: 5) { Text(title).font(.title2.weight(.semibold)); Text(subtitle).font(.callout).secondaryText() }; Spacer() }.padding(24)
            Divider()
            ScrollView { content().padding(24).frame(maxWidth: .infinity, alignment: .leading) }
            Divider()
            HStack {
                if store.saving { ProgressView().controlSize(.small); Text(localized("Сохранение и пересчёт…")).font(.caption).secondaryText() }
                Spacer()
                Button(localized("Отмена")) { cancel() }.keyboardShortcut(.cancelAction)
                Button(saveTitle, action: save).buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction).disabled(!canSave || store.saving)
            }.padding(18)
        }.frame(minWidth: 620, idealWidth: 700, maxWidth: 780, minHeight: 420, idealHeight: 670, maxHeight: 760)
            .background(Palette.background).interactiveDismissDisabled(dirty)
            .confirmationDialog(localized("Сохранить изменения?"), isPresented: $discard, titleVisibility: .visible) {
                Button(localized("Сохранить"), action: save).disabled(!canSave)
                Button(localized("Отбросить изменения"), role: .destructive) { dismiss() }
                Button(localized("Продолжить редактирование"), role: .cancel) {}
            }
    }
    private func cancel() { if dirty { discard = true } else { dismiss() } }
}
struct FieldLabel<Content: View>: View {
    var title: String
    @ViewBuilder var content: () -> Content
    var body: some View { VStack(alignment: .leading, spacing: 7) { Text(title).font(.system(size: 12, weight: .medium)).secondaryText(); content() }.frame(maxWidth: .infinity, alignment: .leading) }
}
struct RatingField: View {
    @Binding var value: String
    var title = localized("Моя оценка фильма")
    var body: some View {
        FieldLabel(title: title) {
            HStack {
                TextField("1–10", text: $value).frame(width: 70)
                Menu { ForEach(2...20, id: \.self) { n in Button(Rating.text(n)) { value = Rating.text(n) } }; Divider(); Button(localized("Без оценки")) { value = "" } } label: { Image(systemName: "chevron.up.chevron.down") }
                    .menuStyle(.borderlessButton).fixedSize().accessibilityLabel(localized("Выбрать оценку"))
                Button(localized("Очистить")) { value = "" }.buttonStyle(.plain).font(.caption).secondaryText()
            }
            if !value.isEmpty && (try? Rating.parse(value)) == nil { Text(localized("От 1 до 10, шаг 0,5. Например: 8,5")).font(.caption).foregroundStyle(Palette.error) }
        }
    }
}
