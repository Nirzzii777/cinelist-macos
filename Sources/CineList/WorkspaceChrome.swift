import SwiftUI
import CineCore

struct WorkspaceSidebar<Navigation: View>: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var tv: TVStore
    var settings: () -> Void
    @ViewBuilder var navigation: () -> Navigation

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "film").font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Palette.accent)
                Text("CINELIST").font(.system(size: 15, weight: .semibold)).tracking(1.1)
                Spacer(minLength: 0)
            }.padding(.horizontal, 17).padding(.vertical, 17)

            MediaModePicker().padding(.horizontal, 12).padding(.bottom, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 17, content: navigation)
                    .padding(.horizontal, 9).padding(.vertical, 8)
            }.defaultScrollAnchor(.top)

            Divider()
            VStack(alignment: .leading, spacing: 4) {
                libraryMenu
                SidebarLink(title: localized("Как пользоваться"), icon: "questionmark.circle") { store.guide = .reference }
                SidebarLink(title: localized("Настройки"), icon: "gearshape", action: settings)
            }.padding(.horizontal, 9).padding(.vertical, 10)
        }
        .frame(width: 204)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.sidebar)
    }

    private var libraryMenu: some View {
        Menu {
            Button(localized("Мой архив"), systemImage: store.isDemo ? "externaldrive" : "checkmark") {
                openLibrary("Personal")
            }
            Button(localized("Демоархив"), systemImage: store.isDemo ? "checkmark" : "play.rectangle") {
                openLibrary("Demo")
            }
        } label: {
            Label(store.isDemo ? localized("Демоархив") : localized("Мой архив"), systemImage: store.isDemo ? "play.rectangle" : "externaldrive")
                .font(.system(size: 12, weight: .medium))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .padding(.horizontal, 9).padding(.vertical, 6)
        .disabled(store.loading || store.saving || tv.loading || tv.saving)
        .help(localized("Переключить личную и демонстрационную библиотеки"))
    }

    private func openLibrary(_ name: String) {
        guard name != store.mode else { return }
        Task { await store.switchLibrary(name) }
    }
}

struct SidebarGroup<Content: View>: View {
    var title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 11, weight: .semibold)).secondaryText()
                .padding(.leading, 9).padding(.bottom, 3).accessibilityAddTraits(.isHeader)
            content()
        }
    }
}

struct SidebarLink: View {
    var title: String
    var icon: String
    var selected = false
    var count: Int? = nil
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon).font(.system(size: 13, weight: .medium))
                    .foregroundStyle(selected ? Palette.accent : Palette.secondary).frame(width: 17)
                Text(title).font(.system(size: 12, weight: selected ? .semibold : .regular)).lineLimit(1)
                Spacer(minLength: 3)
                if let count {
                    Text(count, format: .number).font(.caption2).monospacedDigit().secondaryText()
                }
            }.padding(.horizontal, 9).frame(height: 30)
                .background(selected ? Palette.accent.opacity(0.13) : hovering ? Palette.raised.opacity(0.55) : .clear, in: RoundedRectangle(cornerRadius: 5))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct WorkspaceHeader<Tools: View>: View {
    var title: String
    var back: (() -> Void)? = nil
    @ViewBuilder var tools: () -> Tools

    var body: some View {
        HStack(spacing: 12) {
            if let back {
                Button(action: back) { Image(systemName: "chevron.left").frame(width: 17, height: 19) }
                    .accessibilityLabel(localized("Назад")).help(localized("Назад")).controlSize(.regular)
            }
            Text(title).font(.system(size: back == nil ? 24 : 16, weight: .semibold))
                .lineLimit(1).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 12)
            tools()
        }
        .padding(.horizontal, 24).frame(minHeight: 58)
        .background(Palette.surface)
    }
}

struct ArchiveSearchField: View {
    @Binding var query: String
    var prompt: String
    var focused: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").secondaryText().accessibilityHidden(true)
            TextField(prompt, text: $query).textFieldStyle(.plain).focused(focused)
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").secondaryText() }
                    .buttonStyle(.plain).accessibilityLabel(localized("Очистить поиск"))
            }
        }
        .font(.system(size: 12)).padding(.horizontal, 9).frame(height: 28)
        .frame(minWidth: 140, idealWidth: 195, maxWidth: 230)
        .background(Palette.background, in: RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(focused.wrappedValue ? Palette.accent : Palette.border, lineWidth: 1))
    }
}

struct AddMediaMenu: View {
    var title: String
    var search: () -> Void
    var manual: () -> Void

    var body: some View {
        Menu {
            Button(localized("Найти в TMDB"), systemImage: "magnifyingglass", action: search)
            Button(localized("Добавить вручную"), systemImage: "pencil", action: manual)
        } label: {
            Label(title, systemImage: "plus").font(.system(size: 12, weight: .semibold))
        }
        .menuStyle(.borderlessButton)
        .fixedSize().padding(.horizontal, 9).frame(height: 28)
        .background(Palette.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
        .foregroundStyle(Palette.accent)
    }
}
