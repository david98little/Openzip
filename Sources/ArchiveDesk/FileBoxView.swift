import AppKit
import ArchiveCore
import SwiftUI
import UniformTypeIdentifiers

struct FileBoxView: View {
    @ObservedObject var tools: FloatingToolsController
    @ObservedObject var box: FileBoxStore
    @EnvironmentObject private var store: ArchiveStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var dropTargeted = false

    private let columns = [GridItem(.adaptive(minimum: 106, maximum: 124), spacing: 10, alignment: .top)]

    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 0) {
                header
                Rectangle().fill(Color.primary.opacity(0.07)).frame(height: 1)
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Rectangle().fill(Color.primary.opacity(0.07)).frame(height: 1)
                footer
            }
            if dropTargeted {
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .fill(Color.brand.opacity(0.10))
                    .overlay {
                        RoundedRectangle(cornerRadius: 30, style: .continuous)
                            .strokeBorder(Color.brand.opacity(0.70), style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                            .padding(6)
                    }
                    .overlay {
                        VStack(spacing: 10) {
                            ZStack {
                                Circle().fill(Color.brandFill).frame(width: 58, height: 58)
                                Image(systemName: "tray.and.arrow.down.fill")
                                    .font(.system(size: 24, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                            Text("松手放入文件盒")
                                .font(.system(size: 16, weight: .bold))
                            Text("只记住路径，不会移动或复制原文件")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .transition(.opacity)
            }
            if let route = tools.menuBarDropPreview, case .fileBox = route {
                MenuBarDropOverlay(route: route)
                    .transition(.opacity)
            }
        }
        .frame(width: 412, height: 492)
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
                box.add(urls)
            }
            return true
        }
        .animation(.easeOut(duration: 0.16), value: dropTargeted)
        .animation(.easeOut(duration: 0.16), value: tools.menuBarDropPreview)
        .onChange(of: store.operation == nil) { _, idle in
            guard idle, box.compressionInProgress else { return }
            let created = store.notice?.message.hasPrefix("已创建") == true
            box.finishCompression(success: created, message: store.notice?.message)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            AppMark(size: 35)
            VStack(alignment: .leading, spacing: 2) {
                Text("文件盒")
                    .font(.system(size: 14.8, weight: .bold))
                    .foregroundStyle(Color.primary.opacity(0.94))
                Group {
                    if let operation = store.operation {
                        HStack(spacing: 5) {
                            ProgressView().controlSize(.mini)
                            Text(operation.title)
                                .foregroundStyle(Color.brand)
                                .lineLimit(1)
                        }
                    } else if let status = box.statusMessage {
                        Text(status)
                            .foregroundStyle(Color.brand)
                            .lineLimit(1)
                    } else {
                        Text(box.items.isEmpty ? "拖入文件，随时查看、压缩或拖出" : "\(box.items.count) 个项目 · 拖出即可发送")
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .font(.system(size: 10.8, weight: .medium))
            }
            Spacer(minLength: 6)
            FloatingRoundButton(symbol: tools.boxPinned ? "pin.fill" : "pin", help: tools.boxPinned ? "取消置顶" : "置顶窗口", diameter: 29) {
                tools.boxPinned.toggle()
            }
            FloatingRoundButton(symbol: "xmark", help: "关闭文件盒", diameter: 29) {
                tools.hideFileBox()
            }
        }
        .padding(.horizontal, 17)
        .frame(height: 58)
    }

    @ViewBuilder
    private var content: some View {
        if box.items.isEmpty {
            VStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(Color.brand.opacity(colorScheme == .dark ? 0.11 : 0.07))
                        .frame(width: 78, height: 78)
                    Image(systemName: "tray.and.arrow.down")
                        .font(.system(size: 31, weight: .light))
                        .foregroundStyle(Color.brand)
                }
                Text("先放进去，再一起处理。")
                    .font(.system(size: 15.5, weight: .bold, design: .rounded))
                Text("把文件或文件夹拖到这里，也可以点击选择。\n文件留在原位，可随时预览、压缩或拖出发送。")
                    .font(.system(size: 11.5, weight: .medium))
                    .lineSpacing(3)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                Button {
                    box.chooseFiles()
                } label: {
                    Label("选择文件…", systemImage: "plus")
                        .frame(minWidth: 112)
                }
                .buttonStyle(GlassActionButtonStyle(prominent: true))
                .padding(.top, 2)
            }
            .padding(.horizontal, 24)
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: columns, alignment: .center, spacing: 10) {
                    ForEach(box.items) { item in
                        FileBoxTile(
                            item: item,
                            selected: box.selection.contains(item.id),
                            thumbnail: box.thumbnails[item.id]
                        ) {
                            box.toggleSelection(item, extending: NSEvent.modifierFlags.contains(.command))
                        } onOpen: {
                            box.open(item)
                        } onRemove: {
                            box.selectOnly(item)
                            box.removeSelected()
                        } onReveal: {
                            box.selectOnly(item)
                            box.revealSelected()
                        }
                        .task(id: item.id) {
                            box.retryThumbnailIfNeeded(for: item)
                        }
                    }
                }
                .padding(.horizontal, 15)
                .padding(.vertical, 13)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button {
                box.quickCompress(using: store)
            } label: {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 0.12, green: 0.56, blue: 1.0), Color(red: 0.0, green: 0.42, blue: 0.90)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    Circle().strokeBorder(Color.white.opacity(0.34), lineWidth: 0.8)
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white.opacity(0.98))
                }
                .frame(width: 36, height: 36)
                .shadow(color: Color.brand.opacity(0.34), radius: 6, y: 3)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!box.canQuickCompress || store.isBusy)
            .opacity(!box.canQuickCompress || store.isBusy ? 0.48 : 1)
            .help(compressHelp)
            .accessibilityLabel(box.selection.isEmpty ? "快速压缩全部项目为 ZIP" : "快速压缩所选项目为 ZIP")

            FloatingRoundButton(symbol: "arrow.uturn.backward", help: "撤销上次从文件盒移除", disabled: !box.canUndo, diameter: 32) {
                box.undoRemoval()
            }

            Spacer(minLength: 4)

            Menu {
                ForEach(FileBoxStore.quickDestinations) { option in
                    Button {
                        box.setDestination(option.url)
                    } label: {
                        if option.url.standardizedFileURL.path == box.destination.standardizedFileURL.path {
                            Label(option.title, systemImage: "checkmark")
                        } else {
                            Label(option.title, systemImage: option.symbol)
                        }
                    }
                }
                Divider()
                Button {
                    box.chooseDestinationFolder()
                } label: {
                    Label("选择其他文件夹…", systemImage: "folder.badge.plus")
                }
                Button {
                    box.revealDestination()
                } label: {
                    Label("在访达中打开保存位置", systemImage: "arrow.up.forward.square")
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "folder.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.brand)
                    Text(box.destinationTitle)
                        .font(.system(size: 12.3, weight: .semibold))
                        .foregroundStyle(Color.primary.opacity(0.86))
                        .lineLimit(1)
                        .frame(maxWidth: 98)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 11)
                .frame(height: 33)
                .glassEffect(.regular.interactive(), in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.24 : 0.64), lineWidth: 0.75))
                .contentShape(Capsule())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("快速压缩的保存位置，点击可以更换")
            .accessibilityLabel("压缩包保存位置：\(box.destinationTitle)")

            Spacer(minLength: 4)

            FloatingRoundButton(symbol: "trash", help: "从文件盒移除所选项目（不会删除原文件）", disabled: box.selection.isEmpty, diameter: 32) {
                box.removeSelected()
            }
        }
        .padding(.horizontal, 15)
        .frame(height: 60)
    }

    private var compressHelp: String {
        if box.items.isEmpty { return "先放入要压缩的文件" }
        if !box.canQuickCompress {
            return "所选项目已不在原位置，请重新选择可用项目或撤销移除"
        }
        if !box.selection.isEmpty {
            return "把所选的 \(box.quickCompressionCandidates.count) 个可用项目快速压缩为 ZIP，保存到“\(box.destinationTitle)”"
        }
        return "把文件盒中的全部项目快速压缩为 ZIP，保存到“\(box.destinationTitle)”"
    }
}

private struct FileBoxTile: View {
    let item: FileBoxItem
    let selected: Bool
    let thumbnail: NSImage?
    let onSelect: () -> Void
    let onOpen: () -> Void
    let onRemove: () -> Void
    let onReveal: () -> Void
    @State private var hovering = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
        Button(action: onSelect) {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.white.opacity(colorScheme == .dark ? 0.055 : 0.64))
                    if let thumbnail, !item.isDirectory {
                        Image(nsImage: thumbnail)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .padding(4)
                    } else {
                        FileGlyph(entry: ArchiveEntry(path: item.name, isDirectory: item.isDirectory), size: 52)
                            .opacity(item.exists ? 1 : 0.46)
                    }
                    if !item.exists {
                        VStack {
                            Spacer()
                            Text("找不到文件")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.ultraThinMaterial, in: Capsule())
                                .padding(.bottom, 5)
                        }
                    }
                }
                .frame(height: 82)
                .frame(maxWidth: .infinity)
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.07), lineWidth: 0.7)
                }

                Text(item.name)
                    .font(.system(size: 11.3, weight: selected ? .semibold : .medium))
                    .foregroundStyle(Color.primary.opacity(item.exists ? (selected ? 0.96 : 0.86) : 0.48))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.horizontal, 2)
            }
            .padding(7)
            .padding(.bottom, 1)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .glassEffect(
            selected
                ? .regular.tint(Color.brand.opacity(0.17)).interactive()
                : (hovering ? .regular.interactive() : .identity),
            in: shape
        )
        .overlay {
            shape.strokeBorder(selected ? Color.brand.opacity(0.54) : Color.clear, lineWidth: 1.15)
                .allowsHitTesting(false)
        }
        .shadow(color: Color.black.opacity(hovering ? (colorScheme == .dark ? 0.24 : 0.10) : 0.02), radius: hovering ? 9 : 2, y: hovering ? 4 : 1)
        .onHover { hovering = $0 }
        .simultaneousGesture(TapGesture(count: 2).onEnded { onOpen() })
        .onDrag {
            NSItemProvider(contentsOf: item.url) ?? NSItemProvider()
        }
        .contextMenu {
            Button("打开") { onOpen() }
                .disabled(!item.exists)
            Button("在访达中显示") { onReveal() }
                .disabled(!item.exists)
            Divider()
            Button("从文件盒移除", role: .destructive) { onRemove() }
        }
        .help(item.exists ? "\(item.name)\n点击选择 · 双击打开 · 拖出即可发送" : "\(item.name)\n原文件已被移动或删除")
        .animation(.easeOut(duration: 0.13), value: hovering)
        .animation(.easeOut(duration: 0.14), value: selected)
    }
}
