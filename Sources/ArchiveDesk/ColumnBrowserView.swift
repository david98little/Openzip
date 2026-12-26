import AppKit
import ArchiveCore
import SwiftUI

struct ArchiveColumnBrowser: View {
    @EnvironmentObject private var store: ArchiveStore
    @Environment(\.colorScheme) private var colorScheme

    private struct Column: Identifiable {
        let path: String
        let title: String
        let entries: [ArchiveEntry]
        let chosenID: String?
        let isCurrent: Bool

        var id: String { path.isEmpty ? "__root__" : path }
    }

    private var columns: [Column] {
        guard let listing = store.listing else { return [] }
        var directories: [String] = [""]
        var built = ""
        for component in store.currentDirectory.split(separator: "/") {
            built = built.isEmpty ? String(component) : built + "/" + component
            directories.append(built)
        }
        return directories.enumerated().map { index, directory in
            let entries = store.entries(in: directory)
            var chosen: String?
            if index + 1 < directories.count {
                chosen = directories[index + 1]
            } else if directory == store.currentDirectory, store.selection.count == 1 {
                let selectedID = store.selection.first!
                if entries.contains(where: { $0.id == selectedID }) { chosen = selectedID }
            }
            let title: String
            if directory.isEmpty {
                title = store.currentArchiveTitle ?? listing.url.lastPathComponent
            } else {
                title = (directory as NSString).lastPathComponent
            }
            return Column(path: directory, title: title, entries: entries, chosenID: chosen, isCurrent: directory == store.currentDirectory)
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let items = columns
            let columnWidth: CGFloat = proxy.size.width >= 900 ? 244 : (proxy.size.width >= 720 ? 228 : 216)
            ScrollViewReader { scroller in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(items) { column in
                            columnPane(column, width: columnWidth, totalColumns: items.count)
                                .id(column.id)
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                }
                .onChange(of: store.currentDirectory) { _, _ in
                    guard let last = columns.last else { return }
                    withAnimation(.snappy(duration: 0.24)) {
                        scroller.scrollTo(last.id, anchor: .trailing)
                    }
                }
                .onChange(of: store.viewMode) { _, mode in
                    guard mode == .columns, let last = columns.last else { return }
                    scroller.scrollTo(last.id, anchor: .trailing)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func columnPane(_ column: Column, width: CGFloat, totalColumns: Int) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            #if os(macOS)
            if totalColumns > 1 {
                HStack(spacing: 5) {
                    Text(column.title)
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 15)
                .frame(height: 31)
                .accessibilityLabel("分栏：\(column.title)")
            }
            #endif
            if column.entries.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: store.isSearching ? "doc.text.magnifyingglass" : "folder")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(.secondary.opacity(0.70))
                    Text(store.isSearching ? "没有找到匹配的文件" : "此文件夹为空")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 58)
                Spacer(minLength: 0)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 3) {
                        ForEach(column.entries) { entry in
                            let activeSelection = column.isCurrent && store.selection.contains(entry.id) && (!entry.isDirectory || FlowActionPlanner.isApplication(entry))
                            ColumnEntryRow(
                                entry: entry,
                                selected: column.chosenID == entry.id || activeSelection,
                                activeFileSelection: activeSelection
                            )
                        }
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, totalColumns > 1 ? 5 : 10)
                }
            }
        }
        .frame(width: width)
        .frame(maxHeight: .infinity, alignment: .top)
        .background {
            if totalColumns > 1 && column.path.isEmpty {
                shape.fill(Color.white.opacity(colorScheme == .dark ? 0.025 : 0.17))
            } else if totalColumns > 1 && column.isCurrent {
                shape.fill(Color.white.opacity(colorScheme == .dark ? 0.022 : 0.11))
            }
        }
        .overlay(alignment: .trailing) {
            if totalColumns > 1 {
                LinearGradient(
                    colors: [Color.primary.opacity(0.025), Color.primary.opacity(0.095), Color.primary.opacity(0.025)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(width: 1)
                .padding(.vertical, 9)
            }
        }
    }
}

private struct ColumnEntryRow: View {
    @EnvironmentObject private var store: ArchiveStore
    let entry: ArchiveEntry
    let selected: Bool
    let activeFileSelection: Bool
    @State private var hovering = false
    @State private var rowFrame: CGRect = .zero
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        Button {
            store.clickColumnEntry(entry, extendingSelection: NSEvent.modifierFlags.contains(.command))
        } label: {
            HStack(spacing: 7) {
                ArchiveEntryIcon(entry: entry, style: .list)
                Text(entry.name)
                    .font(.system(size: 12.8, weight: activeFileSelection ? .semibold : .medium))
                    .foregroundStyle(Color.primary.opacity(selected ? 0.96 : 0.87))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 2)
                if entry.isDirectory && !FlowActionPlanner.isApplication(entry) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(selected ? Color.brand.opacity(0.9) : Color.secondary.opacity(0.68))
                } else if entry.isUnsafe {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.orange)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 39)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .glassEffect(
            selected
                ? .regular.tint(Color.brand.opacity(activeFileSelection ? 0.17 : 0.13)).interactive()
                : (hovering ? .regular.interactive() : .identity),
            in: shape
        )
        .overlay {
            shape.strokeBorder(selected ? Color.brand.opacity(activeFileSelection ? 0.48 : 0.26) : Color.clear, lineWidth: activeFileSelection ? 1.1 : 0.8)
                .allowsHitTesting(false)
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
            if !entry.isDirectory {
                store.handleDoubleClick(entry, inSearch: false)
            }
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
        .animation(.snappy(duration: 0.16), value: selected)
        .animation(.easeOut(duration: 0.13), value: hovering)
        .help(entry.name)
    }
}
