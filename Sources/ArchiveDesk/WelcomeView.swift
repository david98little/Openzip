import ArchiveCore
import SwiftUI

struct WelcomeView: View {
    @EnvironmentObject private var store: ArchiveStore
    @State private var dropHovering = false

    // The hero surface, recent header and recent-card viewport all occupy this
    // exact centred column. Do not add per-section widths or horizontal insets.
    private let contentWidth: CGFloat = 700
    private let recentSpacing: CGFloat = 10

    private var visibleRecentArchives: [RecentArchive] {
        Array(store.recentArchives.prefix(5))
    }

    private var recentCardWidth: CGFloat {
        let count = visibleRecentArchives.count
        guard count > 0 else { return 214 }
        if count <= 3 {
            return (contentWidth - recentSpacing * CGFloat(count - 1)) / CGFloat(count)
        }
        return 214
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 18)
            hero
            if !store.recentArchives.isEmpty {
                recentSection
                    .padding(.top, 20)
            }
            Spacer(minLength: 16)
            footer
                .padding(.bottom, 18)
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var hero: some View {
        VStack(spacing: 0) {
            AppMark(size: 88)
                .padding(.bottom, 15)

            Text("文件先进来，再看清楚。")
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .tracking(-0.7)

            Text("像浏览文件夹一样查看压缩包，预览需要的文件，再把它放到合适的位置。")
                .font(.system(size: 14.5, weight: .medium))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .padding(.top, 8)
                .padding(.bottom, 21)

            Button {
                store.chooseArchive()
            } label: {
                HStack(spacing: 17) {
                    ZStack {
                        Circle()
                            .fill(Color.brand.opacity(dropHovering ? 0.18 : 0.10))
                            .frame(width: 54, height: 54)
                        Image(systemName: "arrow.down.doc.fill")
                            .font(.system(size: 23, weight: .semibold))
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(Color.brand)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("把压缩包拖到这里，或点击选择文件")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(.primary)
                        Text("支持 ZIP、7Z、RAR、TAR、GZ、DMG 等常见格式")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 12)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color.brand.opacity(0.82))
                        .offset(x: dropHovering ? 3 : 0)
                }
                .padding(.horizontal, 22)
                .frame(width: 592, height: 108)
                .background {
                    RoundedRectangle(cornerRadius: 23, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(dropHovering ? 0.34 : 0.20),
                                    Color.brand.opacity(dropHovering ? 0.12 : 0.055),
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 23, style: .continuous)
                        .strokeBorder(
                            Color.brand.opacity(dropHovering ? 0.64 : 0.36),
                            style: StrokeStyle(lineWidth: 1.25, dash: [7, 6])
                        )
                }
                .contentShape(RoundedRectangle(cornerRadius: 23, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                withAnimation(.snappy(duration: 0.2)) { dropHovering = hovering }
            }
            .accessibilityLabel("选择要打开的压缩包")

            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 12) {
                    Button {
                        store.chooseArchive()
                    } label: {
                        Label("打开压缩包", systemImage: "folder.fill")
                            .frame(minWidth: 136)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Color.brandFill)
                    .controlSize(.large)
                    .keyboardShortcut("o", modifiers: [.command])

                    Button {
                        store.showCreateSheet = true
                    } label: {
                        Label("新建压缩包", systemImage: "plus")
                            .frame(minWidth: 136)
                    }
                    .buttonStyle(.glass(.regular.interactive()))
                    .controlSize(.large)
                    .keyboardShortcut("n", modifiers: [.command])
                }
            }
            .padding(.top, 19)
        }
        .padding(.horizontal, 38)
        .padding(.vertical, 29)
        .frame(width: contentWidth)
        .glassSurface(radius: 34, interactive: true)
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("最近打开")
                    .font(.system(size: 13, weight: .bold))
                Spacer()
                Text("最多保留 8 个本机记录")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.tertiary)
            }
            .frame(width: contentWidth)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: recentSpacing) {
                    ForEach(visibleRecentArchives) { recent in
                        Button {
                            store.open(recent.url)
                        } label: {
                            HStack(spacing: 10) {
                                ArchiveGlyph(kind: recent.kind, size: 34)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(recent.name)
                                        .font(.system(size: 12, weight: .semibold))
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Text(recent.kind.title)
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 11)
                            .frame(width: recentCardWidth, height: 58)
                            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .glassSurface(radius: 18, interactive: true)
                        .contextMenu {
                            Button("从最近打开中移除", role: .destructive) { store.removeRecent(recent) }
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            .frame(width: contentWidth, alignment: .leading)
        }
        .frame(width: contentWidth, alignment: .leading)
    }

    private var footer: some View {
        HStack(spacing: 7) {
            Image(systemName: "checkmark.shield.fill")
                .foregroundStyle(Color.mint)
                .symbolRenderingMode(.hierarchical)
            Text("文件内容、路径和密码都留在这台 Mac 上")
            Text("·")
            Text("内置 7-Zip 26 引擎")
        }
        .font(.system(size: 11.5, weight: .medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: Capsule())
    }
}
