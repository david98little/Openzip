import ArchiveCore
import Foundation
import SwiftUI

/// Full-card prompt shown while files hover over the menu bar icon. The mini
/// surface it targets pops up underneath the icon and explains what a drop
/// will do for this exact type of Finder item.
struct MenuBarDropOverlay: View {
    let route: MenuBarDropRoute
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            AppBackground()
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(Color.brand.opacity(colorScheme == .dark ? 0.14 : 0.09))
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .strokeBorder(Color.brand.opacity(0.68), style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                .padding(6)
            VStack(spacing: 9) {
                ZStack {
                    Circle().fill(Color.brandFill).frame(width: 58, height: 58)
                    Image(systemName: symbol)
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.white)
                }
                Text(title)
                    .font(.system(size: 16, weight: .bold))
                Text(detail)
                    .font(.system(size: 11.8, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.horizontal, 30)
                if let caption {
                    Text(caption)
                        .font(.system(size: 10.8, weight: .medium))
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
            }
        }
        .allowsHitTesting(false)
    }

    private var symbol: String {
        switch route {
        case .openArchive: return "arrow.down.doc.fill"
        case .fileBox: return "tray.and.arrow.down.fill"
        }
    }

    private var title: String {
        switch route {
        case .openArchive: return "松手用 Mini 打开"
        case .fileBox: return "松手放入文件盒"
        }
    }

    private var detail: String {
        switch route {
        case .openArchive(let url, let kind):
            return "\(kind.title) · \(url.lastPathComponent)"
        case .fileBox(let urls):
            guard let first = urls.first else { return "文件盒" }
            if urls.count == 1 {
                return "\(isDirectory(first) ? "文件夹" : "文件") · \(first.lastPathComponent)"
            }
            if urls.count > 1, let name = urls.dropFirst().first?.lastPathComponent {
                return "\(urls.count) 个项目 · \(first.lastPathComponent)、\(name) 等"
            }
            return "\(urls.count) 个项目"
        }
    }

    private var caption: String? {
        switch route {
        case .openArchive:
            return "打开后可浏览、预览并解压全部或所选文件"
        case .fileBox:
            return "只记住路径，不会移动或复制原文件"
        }
    }

    private func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
    }
}
