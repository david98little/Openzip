import ArchiveCore
import SwiftUI

struct FlowActionBar: View {
    @EnvironmentObject private var store: ArchiveStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let selected = store.selectedEntries
        let intent = FlowActionPlanner.intent(for: selected)
        HStack(spacing: 3) {
            if selected.count == 1, let entry = selected.first, !entry.isDirectory, intent == .extract {
                FlowBarButton(title: "预览", symbol: "eye", prominent: false, help: "快速预览（空格）") {
                    store.toggleQuickPreview()
                }
            }
            if intent != .extract {
                FlowBarButton(title: "解压", symbol: "arrow.down.to.line.compact", prominent: false, help: "将所选项目解压到指定文件夹") {
                    store.extractSelected()
                }
            }
            FlowBarButton(title: intent.primaryTitle, symbol: intent.primarySymbol, prominent: true, help: primaryHelp(intent, count: selected.count)) {
                switch intent {
                case .extract: store.extractSelected()
                case .openFolder: store.activateSelectedEntry()
                case .openArchive: store.openSelectedNestedArchive()
                case .installFonts: store.installSelectedFonts()
                case .installApps: store.installSelectedApps()
                }
            }
        }
        .padding(6)
        .glassEffect(.regular.interactive(), in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(
                    LinearGradient(
                        colors: colorScheme == .dark
                            ? [Color.white.opacity(0.36), Color.white.opacity(0.06), Color.white.opacity(0.14)]
                            : [Color.white.opacity(0.94), Color.white.opacity(0.32), Color.black.opacity(0.07)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
                .allowsHitTesting(false)
        }
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.32 : 0.15), radius: 16, y: 7)
        .animation(.snappy(duration: 0.2), value: intent)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("所选项目的快捷操作")
    }

    private func primaryHelp(_ intent: FlowIntent, count: Int) -> String {
        switch intent {
        case .extract: return "解压所选的 \(count) 个项目到指定文件夹"
        case .openFolder: return "进入所选文件夹"
        case .openArchive: return "不先解压，直接像文件夹一样浏览这个压缩包"
        case .installFonts: return "把这 \(count) 个字体安装到当前用户的字体库"
        case .installApps: return "把所选应用安装到当前用户的“应用程序”文件夹"
        }
    }
}

private struct FlowBarButton: View {
    let title: String
    let symbol: String
    let prominent: Bool
    let help: String
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: prominent ? 11.5 : 11, weight: .bold))
                    .symbolRenderingMode(.hierarchical)
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(prominent ? Color.white.opacity(0.98) : Color.primary.opacity(0.86))
            .padding(.horizontal, prominent ? 15 : 12)
            .frame(height: 32)
            .background {
                if prominent {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 0.11, green: 0.55, blue: 1.0), Color(red: 0.0, green: 0.425, blue: 0.90)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay {
                            Capsule().strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.50), Color.white.opacity(0.06)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.8
                            )
                        }
                        .shadow(color: Color(red: 0.0, green: 0.36, blue: 0.84).opacity(0.38), radius: hovering ? 7 : 4, y: 2)
                } else {
                    Capsule()
                        .fill(Color.primary.opacity(hovering ? (colorScheme == .dark ? 0.10 : 0.065) : 0))
                }
            }
            .contentShape(Capsule())
            .scaleEffect(hovering && isEnabled ? 1.025 : 1)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.5)
        .onHover { hovering = $0 }
        .animation(.snappy(duration: 0.14), value: hovering)
        .help(help)
        .accessibilityLabel(title)
    }
}
