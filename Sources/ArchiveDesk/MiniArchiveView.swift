import AppKit
import ArchiveCore
import SwiftUI
import UniformTypeIdentifiers

struct MiniArchiveView: View {
    @ObservedObject var tools: FloatingToolsController
    @EnvironmentObject private var store: ArchiveStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var previewVisible = false
    @State private var dropTargeted = false
    @FocusState private var searchFocused: Bool

    var body: some View {
        ZStack {
            AppBackground()
            if let listing = store.listing {
                archiveBody(listing)
            } else {
                emptyBody
            }
            if dropTargeted {
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .fill(Color.brand.opacity(0.09))
                    .overlay {
                        RoundedRectangle(cornerRadius: 30, style: .continuous)
                            .strokeBorder(Color.brand.opacity(0.68), style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                            .padding(6)
                    }
                    .overlay {
                        VStack(spacing: 10) {
                            ZStack {
                                Circle().fill(Color.brandFill).frame(width: 58, height: 58)
                                Image(systemName: "arrow.down.doc.fill")
                                    .font(.system(size: 24, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                            Text("松手打开压缩包")
                                .font(.system(size: 16, weight: .bold))
                        }
                    }
                    .transition(.opacity)
            }
            if let route = tools.menuBarDropPreview, case .openArchive = route {
                MenuBarDropOverlay(route: route)
                    .transition(.opacity)
            }
        }
        .frame(width: 388, height: 580)
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: colorScheme == .dark
                            ? [Color.white.opacity(0.34), Color.white.opacity(0.07), Color.white.opacity(0.13)]
                            : [Color.white.opacity(0.99), Color.white.opacity(0.50), Color.black.opacity(0.09)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.0
                )
                .allowsHitTesting(false)
        }
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $dropTargeted) { providers in
            DroppedFileLoader.load(from: providers) { urls in
                if let first = urls.first { store.open(first) }
            }
            return true
        }
        .onChange(of: store.listing?.url) { _, _ in previewVisible = false }
        .onChange(of: store.previewEntryID) { _, entryID in
            if previewVisible && entryID == nil { previewVisible = false }
        }
        .onChange(of: store.selection) { _, _ in
            if previewVisible {
                let selected = store.selectedEntries
                if selected.count != 1 || selected[0].isDirectory { previewVisible = false }
            }
        }
        .animation(.easeOut(duration: 0.16), value: dropTargeted)
        .animation(.easeOut(duration: 0.16), value: tools.menuBarDropPreview)
    }

    private func archiveBody(_ listing: ArchiveListing) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                AppMark(size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.rootArchiveName)
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(Color.primary.opacity(0.94))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("\(listing.files.count) 个文件 · \(Formatters.fileSize(listing.totalSize))")
                        .font(.system(size: 10.8, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 6)
                Text("MINI")
                    .font(.system(size: 9, weight: .heavy, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(Color.brand)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.brand.opacity(colorScheme == .dark ? 0.17 : 0.095), in: Capsule())
            }
            .padding(.horizontal, 17)
            .frame(height: 59)

            if previewVisible {
                miniPreview
                    .transition(.opacity)
            } else {
                searchField
                breadcrumbBar
                Rectangle().fill(Color.primary.opacity(0.07)).frame(height: 1)
                entryList
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            Rectangle().fill(Color.primary.opacity(0.07)).frame(height: 1)
            miniFooter
        }
        .animation(.snappy(duration: 0.22), value: previewVisible)
    }

    private var searchField: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            TextField("搜索压缩包", text: $store.searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .focused($searchFocused)
                .onSubmit {
                    guard store.isSearching, store.displayedEntries.count == 1, let entry = store.displayedEntries.first else { return }
                    store.reveal(entry)
                    store.searchText = ""
                    if !entry.isDirectory { previewVisible = true }
                }
            if !store.searchText.isEmpty {
                Button {
                    store.searchText = ""
                    searchFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 11)
        .frame(height: 34)
        .glassInset(radius: 12)
        .overlay(Capsule().strokeBorder(Color.brand.opacity(searchFocused ? 0.42 : 0), lineWidth: 1.1))
        .padding(.horizontal, 14)
        .padding(.bottom, 4)
    }

    private var breadcrumbBar: some View {
        HStack(spacing: 5) {
            FloatingRoundButton(symbol: "chevron.left", help: "后退", disabled: !store.canGoBack, diameter: 28) { store.goBack() }
            FloatingRoundButton(symbol: "arrow.up", help: "上一级", disabled: !store.canGoUp || store.isSearching, diameter: 28) { store.goUp() }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 3) {
                    ForEach(Array(store.archiveBreadcrumbSteps.enumerated()), id: \.element.id) { index, step in
                        if index > 0 {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 7.5, weight: .bold))
                                .foregroundStyle(.tertiary)
                        }
                        Button {
                            store.selectBreadcrumb(step)
                        } label: {
                            HStack(spacing: 4) {
                                if step.kind == .archive {
                                    Image(systemName: "shippingbox.fill")
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(Color.brand.opacity(step.isCurrent ? 1 : 0.75))
                                }
                                Text(step.title)
                                    .font(.system(size: 11.2, weight: step.isCurrent ? .semibold : .medium))
                                    .foregroundStyle(Color.primary.opacity(step.isCurrent ? 0.94 : 0.76))
                                    .lineLimit(1)
                                    .frame(maxWidth: 120)
                            }
                            .padding(.horizontal, 7)
                            .frame(height: 25)
                            .background(Color.brand.opacity(step.isCurrent ? 0.105 : 0), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    if store.isSearching {
                        Image(systemName: "chevron.right").font(.system(size: 7.5, weight: .bold)).foregroundStyle(.tertiary)
                        Label("搜索", systemImage: "magnifyingglass")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Color.brand)
                            .padding(.horizontal, 7)
                            .frame(height: 25)
                            .background(Color.brand.opacity(0.10), in: Capsule())
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
    }

    @ViewBuilder
    private var entryList: some View {
        let entries = store.displayedEntries
        if entries.isEmpty {
            VStack(spacing: 11) {
                Image(systemName: store.isSearching ? "doc.text.magnifyingglass" : "folder")
                    .font(.system(size: 31, weight: .light))
                    .foregroundStyle(.secondary.opacity(0.76))
                Text(store.isSearching ? "没有找到匹配的文件" : "这个文件夹是空的")
                    .font(.system(size: 13.5, weight: .semibold))
                if store.isSearching {
                    Button("清空搜索") { store.searchText = "" }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.brand)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 2) {
                    ForEach(entries) { entry in
                        MiniEntryRow(
                            entry: entry,
                            selected: store.selection.contains(entry.id),
                            showPath: store.isSearching
                        ) {
                            if store.isSearching {
                                store.reveal(entry)
                                store.searchText = ""
                                if !entry.isDirectory { previewVisible = true }
                            } else if entry.isDirectory {
                                store.enter(entry)
                            } else {
                                store.clickEntry(entry)
                            }
                        } onOpen: {
                            guard !entry.isDirectory else { return }
                            store.clickEntry(entry)
                            previewVisible = true
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 7)
            }
        }
    }

    private var miniPreview: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    previewVisible = false
                } label: {
                    Label("返回列表", systemImage: "chevron.left")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.brand)
                        .padding(.horizontal, 9)
                        .frame(height: 28)
                        .glassEffect(.regular.interactive(), in: Capsule())
                }
                .buttonStyle(.plain)
                Spacer(minLength: 4)
                if let entry = store.selectedEntries.first {
                    Text(entry.name)
                        .font(.system(size: 11.8, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.86))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(entry.name)
                }
            }
            .padding(.horizontal, 13)
            .frame(height: 42)
            Rectangle().fill(Color.primary.opacity(0.07)).frame(height: 1)
            ZStack {
                Color.white.opacity(colorScheme == .dark ? 0.025 : 0.15)
                if store.isPreviewLoading {
                    RichPreviewView(payload: nil, isLoading: true, density: .compact)
                } else if let payload = store.previewPayload {
                    if case .quickLook(let url) = payload {
                        QuickLookPageView(url: url, padding: 6)
                    } else {
                        RichPreviewView(payload: payload, allowsInteraction: true, density: .compact)
                    }
                } else if let url = store.previewFileURL {
                    QuickLookPageView(url: url, padding: 6)
                } else {
                    RichPreviewView(payload: nil, density: .compact)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var miniFooter: some View {
        HStack(spacing: 7) {
            FloatingRoundButton(symbol: "xmark", help: "关闭 Mini 窗口") { tools.hideMini() }
            FloatingRoundButton(symbol: tools.miniPinned ? "pin.fill" : "pin", help: tools.miniPinned ? "取消置顶" : "置顶窗口") {
                tools.miniPinned.toggle()
            }
            FloatingRoundButton(symbol: "arrow.up.left.and.arrow.down.right", help: "切换到完整工作区") {
                tools.hideMini()
                AppCoordinator.shared.showMainWindow()
            }
            Spacer(minLength: 4)
            if store.listing != nil {
                FloatingRoundButton(
                    symbol: previewVisible ? "list.bullet" : "eye",
                    help: previewVisible ? "返回文件列表" : "快速预览所选文件",
                    disabled: store.selectedEntries.count != 1 || store.selectedEntries.first?.isDirectory == true,
                    highlighted: previewVisible
                ) {
                    if previewVisible {
                        previewVisible = false
                    } else {
                        guard let entry = store.selectedEntries.first, !entry.isDirectory else { return }
                        if store.previewEntryID != entry.id || (store.previewFileURL == nil && !store.isPreviewLoading) {
                            store.refreshPreview()
                        }
                        previewVisible = true
                    }
                }
                Button {
                    if store.selection.isEmpty { store.extractAll() } else { store.extractSelected() }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.down.to.line.compact")
                            .font(.system(size: 11.5, weight: .bold))
                        Text(store.selection.isEmpty ? "全部解压" : "解压所选")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(.white.opacity(store.isBusy ? 0.58 : 1))
                    .padding(.horizontal, 14)
                    .frame(height: 34)
                    .background(
                        LinearGradient(
                            colors: [Color(red: 0.10, green: 0.54, blue: 1.0), Color(red: 0.0, green: 0.425, blue: 0.90)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        in: Capsule()
                    )
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.30), lineWidth: 0.7))
                    .shadow(color: Color.brand.opacity(0.30), radius: 5, y: 2)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(store.isBusy)
                .help(store.selection.isEmpty ? "选择位置并解压全部内容" : "选择位置并解压所选项目")
                .accessibilityLabel(store.selection.isEmpty ? "全部解压" : "解压所选")
            }
        }
        .padding(.horizontal, 13)
        .frame(height: 59)
    }

    private var emptyBody: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                AppMark(size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Openzip")
                        .font(.system(size: 14.5, weight: .bold))
                    Text("Mini 轻量窗口")
                        .font(.system(size: 10.8, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("MINI")
                    .font(.system(size: 9, weight: .heavy, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(Color.brand)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.brand.opacity(colorScheme == .dark ? 0.17 : 0.095), in: Capsule())
            }
            .padding(.horizontal, 17)
            .frame(height: 59)
            Spacer()
            AppMark(size: 72)
                .padding(.bottom, 15)
            Text("随手打开，轻松处理。")
                .font(.system(size: 21, weight: .bold, design: .rounded))
            Text("把压缩包拖到这里，或先在完整工作区打开一个压缩包。\nMini 会同步当前目录，可随时展开继续。")
                .font(.system(size: 12.2, weight: .medium))
                .lineSpacing(3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
                .padding(.top, 8)
            VStack(spacing: 8) {
                Button {
                    store.chooseArchive()
                } label: {
                    Label("选择压缩包…", systemImage: "folder.fill")
                        .frame(width: 180)
                }
                .buttonStyle(GlassActionButtonStyle(prominent: true))
                Button {
                    tools.hideMini()
                    AppCoordinator.shared.showMainWindow()
                } label: {
                    Label("打开完整工作区", systemImage: "arrow.up.left.and.arrow.down.right")
                        .frame(width: 180)
                }
                .buttonStyle(GlassActionButtonStyle())
            }
            .padding(.top, 20)
            Spacer()
            HStack(spacing: 7) {
                FloatingRoundButton(symbol: "xmark", help: "关闭 Mini 窗口") { tools.hideMini() }
                FloatingRoundButton(symbol: tools.miniPinned ? "pin.fill" : "pin", help: tools.miniPinned ? "取消置顶" : "置顶窗口") {
                    tools.miniPinned.toggle()
                }
                Spacer()
                Label("ZIP · 7Z · RAR · TAR · GZ", systemImage: "lock.shield.fill")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 15)
            .frame(height: 59)
        }
    }
}

private struct MiniEntryRow: View {
    @EnvironmentObject private var store: ArchiveStore
    let entry: ArchiveEntry
    let selected: Bool
    let showPath: Bool
    let action: () -> Void
    let onOpen: () -> Void
    @State private var hovering = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        Button(action: action) {
            HStack(spacing: 8) {
                ArchiveEntryIcon(entry: entry, style: .list)
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.name)
                        .font(.system(size: 12.6, weight: selected ? .semibold : .medium))
                        .foregroundStyle(Color.primary.opacity(selected ? 0.97 : 0.88))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if showPath && !entry.parentPath.isEmpty {
                        Text(entry.parentPath)
                            .font(.system(size: 9.6, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                Spacer(minLength: 3)
                if entry.isDirectory {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.tertiary)
                } else {
                    Text(Formatters.fileSize(entry.size))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, 8)
            .frame(height: showPath ? 44 : 39)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .glassEffect(
            selected
                ? .regular.tint(Color.brand.opacity(0.18)).interactive()
                : (hovering ? .regular.interactive() : .identity),
            in: shape
        )
        .overlay {
            shape.strokeBorder(selected ? Color.brand.opacity(0.52) : Color.clear, lineWidth: 1.05)
                .allowsHitTesting(false)
        }
        .onHover { hovering = $0 }
        .simultaneousGesture(TapGesture(count: 2).onEnded { onOpen() })
        .animation(.easeOut(duration: 0.12), value: hovering)
        .animation(.easeOut(duration: 0.13), value: selected)
        .help(entry.name)
    }
}

struct FloatingRoundButton: View {
    let symbol: String
    let help: String
    var disabled = false
    var highlighted = false
    var diameter: CGFloat = 30
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: diameter * 0.38, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(highlighted ? Color.white : Color.primary.opacity(disabled ? 0.30 : 0.82))
                .frame(width: diameter, height: diameter)
                .glassEffect(
                    highlighted
                        ? .regular.tint(Color.brandFill.opacity(0.94)).interactive()
                        : .regular.interactive(),
                    in: Circle()
                )
                .overlay {
                    Circle().strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.24 : 0.60), lineWidth: 0.7)
                        .allowsHitTesting(false)
                }
                .contentShape(Circle())
                .scaleEffect(hovering && !disabled ? 1.05 : 1)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.48 : 1)
        .onHover { hovering = $0 }
        .animation(.snappy(duration: 0.14), value: hovering)
        .help(help)
        .accessibilityLabel(help)
    }
}
