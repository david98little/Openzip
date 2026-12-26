import SwiftUI

struct LoadingArchiveOverlay: View {
    @EnvironmentObject private var store: ArchiveStore

    var body: some View {
        if store.isLoadingArchive {
            VStack(spacing: 13) {
                ProgressView()
                    .controlSize(.regular)
                Text("正在读取压缩包…")
                    .font(.system(size: 13, weight: .semibold))
                Text("文件较大时会多花一点时间")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Button("取消") { store.cancelOperation() }
                    .buttonStyle(.glass(.regular.interactive())).controlSize(.small)
                    .padding(.top, 2)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
            .glassSurface(radius: 26, interactive: true)
            .shadow(color: .black.opacity(0.18), radius: 30, y: 14)
            .zIndex(12)
        }
    }
}

struct OperationBanner: View {
    @EnvironmentObject private var store: ArchiveStore

    var body: some View {
        if let operation = store.operation {
            VStack {
                Spacer()
                HStack(spacing: 12) {
                    ZStack {
                        Circle().fill(Color.brand.opacity(0.12)).frame(width: 36, height: 36)
                        ProgressView().controlSize(.small)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(operation.title)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                        Text(operation.detail)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer(minLength: 20)
                    Button("取消") { store.cancelOperation() }
                        .buttonStyle(.glass(.regular.interactive())).controlSize(.small)
                }
                .padding(.horizontal, 14)
                .frame(width: 430, height: 62)
                .glassSurface(radius: 24, interactive: true)
                .shadow(color: .black.opacity(0.20), radius: 26, y: 12)
                .padding(.bottom, 22)
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .zIndex(14)
        }
    }
}

struct NoticeToast: View {
    @EnvironmentObject private var store: ArchiveStore

    var body: some View {
        if let notice = store.notice {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.mint)
                Text(notice.message)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(2)
                if let url = notice.revealURL {
                    Button("在访达中显示") { store.reveal(url) }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.brand)
                }
                IconButton(symbol: "xmark", help: "关闭提示", diameter: 26) {
                    store.dismissNotice()
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 46)
            .glassSurface(radius: 20, interactive: true)
            .shadow(color: .black.opacity(0.16), radius: 20, y: 9)
            .transition(.move(edge: .top).combined(with: .opacity))
            .zIndex(16)
        }
    }
}

struct DropOverlay: View {
    let text: String
    let symbol: String

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(Color.brand.opacity(0.06))
                .ignoresSafeArea()
            VStack(spacing: 15) {
                ZStack {
                    Circle().fill(Color.brandFill).frame(width: 80, height: 80)
                    Image(systemName: symbol)
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(.white)
                }
                .shadow(color: Color.black.opacity(0.28), radius: 18, y: 8)
                Text(text)
                    .font(.system(size: 18, weight: .bold, design: .rounded))
            }
            .padding(.horizontal, 44)
            .padding(.vertical, 34)
            .glassSurface(radius: 30, interactive: true)
            .overlay(
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .strokeBorder(Color.brand.opacity(0.55), style: StrokeStyle(lineWidth: 2, dash: [9, 7]))
            )
            .shadow(color: .black.opacity(0.20), radius: 30, y: 12)
        }
        .transition(.opacity)
    }
}
