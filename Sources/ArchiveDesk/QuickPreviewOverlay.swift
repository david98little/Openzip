import ArchiveCore
import SwiftUI

struct QuickPreviewOverlay: View {
    @EnvironmentObject private var store: ArchiveStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var appeared = false

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .overlay(Color.black.opacity(colorScheme == .dark ? 0.24 : 0.12))
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { store.dismissQuickPreview() }

                if let entry = store.selectedEntries.first {
                    let width = min(max(640, proxy.size.width * 0.72), 940)
                    let height = min(max(460, proxy.size.height * 0.76), 690)
                    previewCard(entry: entry)
                        .frame(width: width, height: height)
                        .background {
                            AppBackground()
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 28, style: .continuous)
                                .strokeBorder(
                                    LinearGradient(
                                        colors: colorScheme == .dark
                                            ? [Color.white.opacity(0.34), Color.white.opacity(0.07), Color.white.opacity(0.13)]
                                            : [Color.white.opacity(0.96), Color.white.opacity(0.40), Color.black.opacity(0.075)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: 1.0
                                )
                                .allowsHitTesting(false)
                        }
                        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.52 : 0.22), radius: 38, y: 18)
                        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.30 : 0.08), radius: 8, y: 3)
                        .scaleEffect(appeared ? 1 : 0.965)
                        .opacity(appeared ? 1 : 0)
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel("快速预览 \(entry.name)")
                }
            }
            .onAppear {
                withAnimation(.snappy(duration: 0.24)) { appeared = true }
            }
        }
        .transition(.opacity)
        .zIndex(40)
    }

    private func previewCard(entry: ArchiveEntry) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                FileGlyph(entry: entry, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.name)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.primary.opacity(0.94))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(entry.name)
                    HStack(spacing: 5) {
                        Text(Formatters.fileSize(entry.size))
                        Text("·")
                        Text(entry.parentPath.isEmpty ? "压缩包根目录" : entry.parentPath)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                if entry.encrypted {
                    Label("已加密", systemImage: "lock.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Color.orange.opacity(0.115), in: Capsule())
                }
                Text(entry.fileExtension.isEmpty ? "FILE" : entry.fileExtension.uppercased())
                    .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color.brand)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.brand.opacity(colorScheme == .dark ? 0.17 : 0.095), in: Capsule())
                    .lineLimit(1)
                IconButton(symbol: "xmark", help: "关闭快速预览（Esc）", diameter: 34) {
                    store.dismissQuickPreview()
                }
            }
            .padding(.leading, 20)
            .padding(.trailing, 18)
            .frame(height: 68)

            Rectangle()
                .fill(Color.primary.opacity(0.07))
                .frame(height: 1)

            previewBody
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.white.opacity(colorScheme == .dark ? 0.018 : 0.035))

            Rectangle()
                .fill(Color.primary.opacity(0.07))
                .frame(height: 1)

            HStack(spacing: 7) {
                Image(systemName: "eye")
                Text("只读快速预览")
                Spacer()
                if store.isPreviewLoading {
                    ProgressView().controlSize(.mini)
                    Text("正在准备")
                } else if store.previewFileURL != nil {
                    Button {
                        store.openSelectedExternally()
                    } label: {
                        Label("用系统应用打开", systemImage: "arrow.up.right.square")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Color.brand)
                    }
                    .buttonStyle(.plain)
                    .help("打开已解出的临时副本，不会修改压缩包")
                }
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 20)
            .frame(height: 38)
        }
    }

    @ViewBuilder
    private var previewBody: some View {
        if store.isPreviewLoading || store.previewPayload == nil && store.previewFileURL == nil {
            RichPreviewView(payload: nil, isLoading: true, density: .regular)
        } else if let payload = store.previewPayload {
            if case .quickLook(let url) = payload {
                SystemQuickLookRepresentable(url: url)
                    .padding(12)
            } else {
                RichPreviewView(payload: payload, allowsInteraction: true, density: .regular)
            }
        } else if let url = store.previewFileURL {
            SystemQuickLookRepresentable(url: url)
                .padding(12)
        } else {
            RichPreviewView(payload: nil, density: .regular)
        }
    }
}
