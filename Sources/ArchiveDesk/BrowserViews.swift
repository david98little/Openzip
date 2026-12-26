import AppKit
import ArchiveCore
import SwiftUI

extension Notification.Name {
    static let focusArchiveSearch = Notification.Name("ArchiveDesk.focusArchiveSearch")
}

struct ArchiveWorkspaceView: View {
    @EnvironmentObject private var store: ArchiveStore
    let listing: ArchiveListing

    var body: some View {
        HStack(spacing: 0) {
            BrowserPanel()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if store.inspectorVisible {
                InspectorPanel()
                    .frame(width: InterfaceMetrics.inspectorWidth)
                    .padding(.top, InterfaceMetrics.inspectorInset)
                    .padding(.trailing, InterfaceMetrics.inspectorInset)
                    .padding(.bottom, InterfaceMetrics.inspectorInset)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.snappy(duration: 0.24), value: store.inspectorVisible)
    }
}

struct BrowserPanel: View {
    @EnvironmentObject private var store: ArchiveStore
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            BrowserNavigationBar(searchFocused: $searchFocused)
            CapsuleDivider()
            Group {
                if store.isSearching {
                    if store.displayedEntries.isEmpty {
                        EmptyBrowserView()
                    } else {
                        EntryTableView(entries: store.displayedEntries, globalResults: true)
                    }
                } else if store.viewMode == .columns {
                    ArchiveColumnBrowser()
                } else if store.displayedEntries.isEmpty {
                    EmptyBrowserView()
                } else if store.viewMode == .list {
                    EntryTableView(entries: store.displayedEntries, globalResults: false)
                } else {
                    EntryGridView(entries: store.displayedEntries, globalResults: false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            CapsuleDivider()
            BrowserStatusBar()
        }
        .padding(.horizontal, InterfaceMetrics.contentHorizontalInset)
        .padding(.top, InterfaceMetrics.browserTopInset)
        .padding(.bottom, 10)
        .onReceive(NotificationCenter.default.publisher(for: .focusArchiveSearch)) { _ in
            searchFocused = true
        }
        .overlay(alignment: .bottom) {
            if !store.selection.isEmpty, !store.isQuickPreviewPresented {
                FlowActionBar()
                    .disabled(store.isBusy)
                    .padding(.bottom, 47)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onChange(of: store.searchText) { _, _ in store.dismissHoverPreview() }
        .onChange(of: store.viewMode) { _, _ in store.dismissHoverPreview() }
        .animation(.snappy(duration: 0.22), value: store.selection)
        .animation(.easeOut(duration: 0.18), value: store.isQuickPreviewPresented)
    }
}

struct BrowserNavigationBar: View {
    @EnvironmentObject private var store: ArchiveStore
    var searchFocused: FocusState<Bool>.Binding
    @State private var breadcrumbContentWidth: CGFloat = 0

    var body: some View {
        HStack(spacing: 10) {
            IconButton(symbol: "chevron.left", help: "后退", disabled: !store.canGoBack) { store.goBack() }
            IconButton(symbol: "chevron.right", help: "前进", disabled: !store.canGoForward) { store.goForward() }
            IconButton(symbol: "arrow.up", help: "上一级文件夹", disabled: !store.canGoUp || store.isSearching) { store.goUp() }

            GeometryReader { viewport in
                let steps = store.archiveBreadcrumbSteps
                let overflows = breadcrumbContentWidth > viewport.size.width + 0.5
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                            if index > 0 {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.tertiary)
                            }
                            Button {
                                store.selectBreadcrumb(step)
                            } label: {
                                HStack(spacing: 5) {
                                    if step.kind == .archive {
                                        Image(systemName: "shippingbox.fill")
                                            .font(.system(size: step.isCurrent ? 12 : 11))
                                            .foregroundStyle(Color.brand.opacity(step.isCurrent ? 1 : 0.78))
                                    }
                                    Text(step.title)
                                        .font(.system(size: 13.5, weight: step.isCurrent ? .semibold : .medium))
                                        .foregroundStyle(Color.primary.opacity(step.isCurrent ? 0.96 : 0.80))
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                        .frame(maxWidth: step.isCurrent ? 176 : 150)
                                }
                                .padding(.horizontal, step.isCurrent ? 11 : 9)
                                .frame(height: InterfaceMetrics.breadcrumbChipHeight)
                                .background(Color.brand.opacity(step.isCurrent ? (step.kind == .archive ? 0.125 : 0.085) : 0), in: Capsule())
                                .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .help(step.title)
                            .id(step.id)
                        }

                        if store.isSearching {
                            Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(.tertiary)
                            Label("搜索“\(store.searchText.trimmingCharacters(in: .whitespacesAndNewlines))”", systemImage: "magnifyingglass")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(Color.brand)
                                .lineLimit(1)
                                .padding(.horizontal, 12)
                                .frame(height: InterfaceMetrics.breadcrumbChipHeight)
                                .background(Color.brand.opacity(0.10), in: Capsule())
                                .id("breadcrumb-search")
                        }
                    }
                    .padding(.horizontal, 5)
                    .background {
                        GeometryReader { content in
                            Color.clear.preference(key: BreadcrumbContentWidthKey.self, value: content.size.width)
                        }
                    }
                }
                // Short paths stay left-aligned; once the trail overflows, anchor
                // it to the active item so deep nested archives remain visible.
                .defaultScrollAnchor(overflows ? .trailing : .leading)
                .onPreferenceChange(BreadcrumbContentWidthKey.self) { width in
                    if abs(breadcrumbContentWidth - width) > 0.25 {
                        breadcrumbContentWidth = width
                    }
                }
            }
            .frame(height: InterfaceMetrics.controlDiameter)
            .glassInset(radius: InterfaceMetrics.controlDiameter / 2)

            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField("搜索压缩包", text: $store.searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .focused(searchFocused)
                if !store.searchText.isEmpty {
                    Button {
                        store.searchText = ""
                        searchFocused.wrappedValue = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .frame(width: 220, height: InterfaceMetrics.controlDiameter)
            .glassInset(radius: InterfaceMetrics.controlDiameter / 2)
            .overlay(
                Capsule()
                    .strokeBorder(Color.brand.opacity(searchFocused.wrappedValue ? 0.52 : 0), lineWidth: 1.4)
            )
        }
        .padding(.horizontal, 14)
        .frame(height: 66)
    }
}

struct BrowserStatusBar: View {
    @EnvironmentObject private var store: ArchiveStore

    var body: some View {
        HStack(spacing: 8) {
            if store.isSearching {
                Text("找到 \(store.displayedEntries.count) 个结果")
            } else {
                Text("\(store.displayedEntries.count) 个项目")
            }
            if !store.selection.isEmpty {
                Text("·")
                Text("已选 \(store.selection.count) 项，\(Formatters.fileSize(store.selectedSize))")
                    .foregroundStyle(Color.brand)
            }
            Spacer()
            if let listing = store.listing {
                if !store.archiveTrail.isEmpty {
                    Text("嵌套浏览 · 只读")
                        .foregroundStyle(.secondary)
                } else {
                    Text(listing.containsEncryptedEntries ? "含加密内容" : (listing.canEdit ? "修改会保存到原压缩包" : "只读"))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .font(.system(size: 11.5, weight: .medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 15)
        .frame(height: 31)
    }
}

struct EmptyBrowserView: View {
    @EnvironmentObject private var store: ArchiveStore

    var body: some View {
        VStack(spacing: 13) {
            ZStack {
                Circle().fill(Color.clear).frame(width: 82, height: 82)
                    .glassEffect(.regular, in: Circle())
                Image(systemName: store.isSearching ? "doc.text.magnifyingglass" : "folder")
                    .font(.system(size: 31, weight: .light))
                    .foregroundStyle(.secondary.opacity(0.8))
            }
            Text(store.isSearching ? "没有找到匹配的文件" : "这个文件夹是空的")
                .font(.system(size: 15, weight: .semibold))
            if store.isSearching {
                Text("换个关键词，或清空搜索继续按文件夹浏览。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                Button("清空搜索") { store.searchText = "" }
                    .buttonStyle(GlassActionButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct EntryTableView: View {
    @EnvironmentObject private var store: ArchiveStore
    let entries: [ArchiveEntry]
    let globalResults: Bool

    var body: some View {
        GeometryReader { geometry in
            let showModified = geometry.size.width >= 650
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Color.clear.frame(width: 30, height: 1)
                    SortHeaderButton(title: "名称", field: .name)
                    SortHeaderButton(title: "大小", field: .size, width: 82)
                    if showModified {
                        SortHeaderButton(title: "修改日期", field: .modified, width: 138)
                    }
                }
                .padding(.horizontal, 20)
                .frame(height: 32)
                .background(Color.white.opacity(0.08))
                CapsuleDivider()

                ScrollView {
                    LazyVStack(spacing: 4) {
                    ForEach(entries) { entry in
                        EntryListRow(entry: entry, globalResults: globalResults, showModified: showModified)
                    }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                }
            }
        }
    }
}

struct SortHeaderButton: View {
    @EnvironmentObject private var store: ArchiveStore
    let title: String
    let field: SortField
    var width: CGFloat? = nil

    var body: some View {
        Button {
            store.toggleSort(field)
        } label: {
            HStack(spacing: 4) {
                Text(title)
                if store.sortField == field {
                    Image(systemName: store.sortAscending ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                }
            }
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(store.sortField == field ? Color.primary.opacity(0.78) : Color.secondary)
            .frame(width: width, alignment: width == nil ? .leading : .trailing)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct EntryTableRow: View {
    let entry: ArchiveEntry
    let showPath: Bool
    let showModified: Bool

    var body: some View {
        HStack(spacing: 10) {
            ArchiveEntryIcon(entry: entry, style: .list)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(entry.name)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if entry.isUnsafe {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.orange)
                            .help("这个路径指向压缩包外部，已标记为不安全")
                    }
                }
                if showPath, !entry.isDirectory {
                    Text(entry.parentPath.isEmpty ? "压缩包根目录" : entry.parentPath)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(entry.isDirectory ? "—" : Formatters.fileSize(entry.size))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .frame(width: 82, alignment: .trailing)
            if showModified {
                Text(Formatters.fileDate(entry.modified))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(width: 138, alignment: .trailing)
            }
        }
        .padding(.horizontal, 4)
        .frame(height: showPath ? 51 : 44)
    }
}

struct EntryListRow: View {
    @EnvironmentObject private var store: ArchiveStore
    let entry: ArchiveEntry
    let globalResults: Bool
    let showModified: Bool
    @State private var hovering = false
    @State private var rowFrame: CGRect = .zero

    private var isSelected: Bool { store.selection.contains(entry.id) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        Button {
            store.clickEntry(entry, extendingSelection: NSEvent.modifierFlags.contains(.command))
        } label: {
            EntryTableRow(entry: entry, showPath: globalResults, showModified: showModified)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
            .padding(.horizontal, 12)
            .glassEffect(
                isSelected
                    ? .regular.tint(Color.brand.opacity(0.15)).interactive()
                    : (hovering ? .regular.interactive() : .identity),
                in: shape
            )
            .overlay {
                shape.strokeBorder(isSelected ? Color.brand.opacity(0.50) : Color.clear, lineWidth: 1.2)
            }
            .contentShape(shape)
            .background(HoverFrameReader(frame: $rowFrame))
            .onHover { inside in
                hovering = inside
                if inside {
                    store.beginHoverPreview(entry, anchor: rowFrame)
                } else {
                    store.endHoverPreview(entry)
                }
            }
            .simultaneousGesture(TapGesture(count: 2).onEnded {
                store.handleDoubleClick(entry, inSearch: globalResults)
            })
            .contextMenu {
                Button("快速预览") {
                    store.selection = [entry.id]
                    store.refreshPreview()
                    store.isQuickPreviewPresented = true
                }
                Button("解压所选项目…") {
                    store.selection = [entry.id]
                    store.refreshPreview()
                    store.extractSelected()
                }
                Divider()
                if let archiveURL = store.rootArchiveURL ?? store.listing?.url {
                    Button("在访达中显示原压缩包") { store.reveal(archiveURL) }
                }
            }
            .animation(.snappy(duration: 0.18), value: isSelected)
            .animation(.easeOut(duration: 0.14), value: hovering)
    }
}

struct EntryGridView: View {
    @EnvironmentObject private var store: ArchiveStore
    let entries: [ArchiveEntry]
    let globalResults: Bool

    private let columns = [GridItem(.adaptive(minimum: 112, maximum: 136), spacing: 16, alignment: .top)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
                ForEach(entries) { entry in
                    EntryGridTile(entry: entry, showPath: globalResults)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 24)
        }
    }
}

struct EntryGridTile: View {
    @EnvironmentObject private var store: ArchiveStore
    let entry: ArchiveEntry
    let showPath: Bool
    @State private var hovering = false
    @State private var tileFrame: CGRect = .zero

    private var isSelected: Bool { store.selection.contains(entry.id) }

    var body: some View {
        Button {
            store.clickEntry(entry)
        } label: {
            VStack(spacing: 9) {
                ArchiveEntryIcon(entry: entry, style: .grid)
                    .shadow(color: .black.opacity(hovering ? 0.14 : 0.06), radius: hovering ? 10 : 5, y: hovering ? 5 : 2)
                VStack(spacing: 2) {
                    Text(entry.name)
                        .font(.system(size: 12.5, weight: .medium))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .truncationMode(.middle)
                    if showPath {
                        Text(entry.parentPath.isEmpty ? "根目录" : entry.parentPath)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    } else {
                        Text(entry.isDirectory ? "文件夹" : Formatters.fileSize(entry.size))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity, minHeight: 140, alignment: .top)
            .contentShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
        }
        .buttonStyle(.plain)
        .glassEffect(
            isSelected
                ? .regular.tint(Color.brand.opacity(0.15)).interactive()
                : (hovering ? .regular.interactive() : .identity),
            in: RoundedRectangle(cornerRadius: 19, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 19, style: .continuous)
                .strokeBorder(isSelected ? Color.brand.opacity(0.50) : Color.clear, lineWidth: 1.2)
        )
        .background(HoverFrameReader(frame: $tileFrame))
        .onHover { inside in
            hovering = inside
            if inside {
                store.beginHoverPreview(entry, anchor: tileFrame)
            } else {
                store.endHoverPreview(entry)
            }
        }
        .simultaneousGesture(TapGesture(count: 2).onEnded { store.handleDoubleClick(entry, inSearch: showPath) })
        .contextMenu {
            Button("快速预览") {
                store.selection = [entry.id]
                store.refreshPreview()
                store.isQuickPreviewPresented = true
            }
            Button("解压所选项目…") {
                store.selection = [entry.id]
                store.refreshPreview()
                store.extractSelected()
            }
        }
        .animation(.easeOut(duration: 0.14), value: hovering)
        .animation(.easeOut(duration: 0.14), value: isSelected)
    }
}

struct InspectorPanel: View {
    @EnvironmentObject private var store: ArchiveStore
    @Environment(\.colorScheme) private var colorScheme

    private var panelShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: InterfaceMetrics.inspectorCornerRadius, style: .continuous)
    }

    private var cardShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: InterfaceMetrics.inspectorCardCornerRadius, style: .continuous)
    }

    private var panelFill: LinearGradient {
        LinearGradient(
            colors: colorScheme == .dark
                ? [Color(red: 0.106, green: 0.157, blue: 0.251), Color(red: 0.071, green: 0.114, blue: 0.192)]
                : [Color(red: 0.918, green: 0.949, blue: 0.996), Color(red: 0.867, green: 0.914, blue: 0.984)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var cardColor: Color {
        colorScheme == .dark
            ? Color(red: 0.051, green: 0.086, blue: 0.145)
            : Color(red: 0.992, green: 0.996, blue: 1.0)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("压缩包详情")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.9) : Color(red: 0.12, green: 0.18, blue: 0.28))
                Spacer()
                IconButton(symbol: "xmark", help: "隐藏检查器") {
                    store.inspectorVisible = false
                }
            }
            .padding(.leading, 24)
            .padding(.trailing, 16)
            .frame(height: InterfaceMetrics.inspectorHeaderHeight)

            ScrollView {
                inspectorContent
                    .padding(17)
                    .frame(maxWidth: .infinity, alignment: .top)
            }
            .clipShape(cardShape)
            .background {
                cardShape
                    .fill(cardColor)
                    .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.24 : 0.055), radius: 10, y: 3)
            }
            .overlay {
                cardShape
                    .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.07 : 0.92), lineWidth: 0.7)
                    .allowsHitTesting(false)
            }
            .padding(.horizontal, InterfaceMetrics.inspectorCardInset)
            .padding(.bottom, InterfaceMetrics.inspectorCardInset)
        }
        .background {
            panelShape
                .fill(panelFill)
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.30 : 0.075), radius: 18, y: 6)
        }
        .overlay {
            panelShape
                .strokeBorder(
                    LinearGradient(
                        colors: colorScheme == .dark
                            ? [Color.white.opacity(0.20), Color.white.opacity(0.05), Color.white.opacity(0.09)]
                            : [Color.white.opacity(0.92), Color.white.opacity(0.30), Color.black.opacity(0.06)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private var inspectorContent: some View {
        let selected = store.selectedEntries
        if selected.isEmpty, let listing = store.listing {
            ArchiveSummaryView(listing: listing)
        } else if selected.count > 1 {
            MultiSelectionSummary(entries: selected)
        } else if let entry = selected.first {
            EntryDetailView(entry: entry)
        }
    }
}

struct ArchiveSummaryView: View {
    @EnvironmentObject private var store: ArchiveStore
    let listing: ArchiveListing

    private var modified: Date? {
        (try? listing.url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
    }

    var body: some View {
        VStack(spacing: 0) {
            ArchiveGlyph(kind: listing.kind, size: 94)
                .padding(.top, 8)
                .padding(.bottom, 18)
            Text(listing.url.lastPathComponent)
                .font(.system(size: 15, weight: .semibold))
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .truncationMode(.middle)
            Text(listing.kind.title)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(.top, 3)
                .padding(.bottom, 20)

            VStack(spacing: 0) {
                DetailRow(label: "大小", value: Formatters.fileSize(listing.totalSize))
                DetailRow(label: "项目", value: "\(listing.files.count) 个文件 · \(listing.directories.count) 个文件夹")
                DetailRow(label: "加密", value: listing.containsEncryptedEntries ? "含加密内容" : "否")
                DetailRow(label: "修改日期", value: Formatters.fileDate(modified))
                DetailRow(label: "编辑", value: store.canEditCurrentArchive ? "可直接修改" : (store.archiveTrail.isEmpty ? "只读" : "嵌套浏览（只读）"), showsDivider: false)
            }
            .padding(.horizontal, 12)
            .glassInset(radius: 16)

            VStack(spacing: 9) {
                Button {
                    store.extractAll()
                } label: {
                    Label("全部解压", systemImage: "arrow.down.to.line.compact")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(GlassActionButtonStyle(prominent: true))
                .disabled(store.isBusy)

                Button {
                    store.reveal(store.rootArchiveURL ?? listing.url)
                } label: {
                    Label("在访达中显示", systemImage: "folder")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(GlassActionButtonStyle())
            }
            .padding(.top, 18)
        }
    }
}

struct DetailRow: View {
    let label: String
    let value: String
    var showsDivider = true

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(label)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text(value)
                    .font(.system(size: 11.5, weight: .medium))
                    .multilineTextAlignment(.trailing)
                    .lineLimit(3)
                    .layoutPriority(1)
                    .textSelection(.enabled)
            }
            .padding(.vertical, 10)
            if showsDivider { CapsuleDivider() }
        }
    }
}

struct MultiSelectionSummary: View {
    @EnvironmentObject private var store: ArchiveStore
    let entries: [ArchiveEntry]

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                Color.clear.frame(width: 92, height: 92)
                    .glassEffect(.regular.tint(Color.brand.opacity(0.18)), in: Circle())
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: 36, weight: .medium))
                    .foregroundStyle(Color.brand)
            }
            Text("已选择 \(entries.count) 个项目")
                .font(.system(size: 15, weight: .semibold))
            Text("合计 \(Formatters.fileSize(entries.reduce(0) { $0 &+ $1.size }))")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
            Button {
                store.extractSelected()
            } label: {
                Label("解压所选项目…", systemImage: "arrow.down.to.line.compact")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(GlassActionButtonStyle(prominent: true))
            .disabled(store.isBusy)

            if store.canEditCurrentArchive {
                Button(role: .destructive) {
                    store.requestRemoveSelected()
                } label: {
                    Label("从压缩包中移除…", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(GlassActionButtonStyle())
                .disabled(store.isBusy)
            }
        }
        .padding(.top, 14)
    }
}

struct EntryDetailView: View {
    @EnvironmentObject private var store: ArchiveStore
    let entry: ArchiveEntry

    var body: some View {
        VStack(spacing: 0) {
            if entry.isDirectory {
                FileGlyph(entry: entry, size: 88)
                    .padding(.top, 12)
                    .padding(.bottom, 18)
            } else {
                PreviewContentView(entry: entry)
                    .frame(height: 214)
                    .padding(.bottom, 16)
            }

            Text(entry.name)
                .font(.system(size: 14.5, weight: .semibold))
                .multilineTextAlignment(.center)
                .lineLimit(4)
                .truncationMode(.middle)
                .textSelection(.enabled)
            Text(kindLabel)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .padding(.top, 3)
                .padding(.bottom, 16)

            VStack(spacing: 0) {
                DetailRow(label: "位置", value: entry.parentPath.isEmpty ? "压缩包根目录" : entry.parentPath)
                if !entry.isDirectory {
                    DetailRow(label: "大小", value: Formatters.fileSize(entry.size))
                    if let packed = entry.packedSize, packed > 0, packed != entry.size {
                        DetailRow(label: "压缩后", value: Formatters.fileSize(packed))
                    }
                    if let method = entry.method { DetailRow(label: "方式", value: method) }
                }
                DetailRow(label: "修改日期", value: Formatters.fileDate(entry.modified))
                if entry.encrypted { DetailRow(label: "保护", value: "密码加密") }
                if let crc = entry.crc { DetailRow(label: "校验码", value: crc, showsDivider: false) }
            }
            .padding(.horizontal, 12)
            .glassInset(radius: 16)

            if !entry.isDirectory {
                VStack(spacing: 9) {
                    if store.previewNeedsPassword(for: entry) {
                        Button {
                            store.unlockPreview()
                        } label: {
                            Label("输入密码并预览", systemImage: "lock.open")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(GlassActionButtonStyle(prominent: true))
                    } else {
                        Button {
                            store.toggleQuickPreview()
                        } label: {
                            Label(store.isQuickPreviewPresented ? "关闭快速预览" : "快速预览", systemImage: store.isQuickPreviewPresented ? "xmark" : "eye")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(GlassActionButtonStyle(prominent: true))
                    }

                    Button {
                        store.openSelectedExternally()
                    } label: {
                        Label("用系统应用打开", systemImage: "arrow.up.right.square")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GlassActionButtonStyle())
                    .disabled(store.previewFileURL == nil && store.isPreviewLoading)
                }
                .padding(.top, 16)
            }

            if store.canEditCurrentArchive {
                Button(role: .destructive) {
                    store.requestRemoveSelected()
                } label: {
                    Label("从压缩包中移除…", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(GlassActionButtonStyle())
                .padding(.top, 9)
                .disabled(store.isBusy)
            }
        }
    }

    private var kindLabel: String {
        if entry.isDirectory { return "文件夹" }
        let ext = entry.fileExtension
        return ext.isEmpty ? "文件" : ext.uppercased() + " 文件"
    }
}


private struct BreadcrumbContentWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
