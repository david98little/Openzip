import ArchiveCore
import SwiftUI

private enum SettingsTab: Hashable {
    case general
    case browsing
    case creation
    case about
}

struct SettingsView: View {
    @EnvironmentObject private var store: ArchiveStore
    @EnvironmentObject private var settings: AppSettings
    @State private var selection: SettingsTab = .general

    var body: some View {
        TabView(selection: $selection) {
            GeneralSettingsView()
                .tabItem { Label("通用", systemImage: "gearshape") }
                .tag(SettingsTab.general)
            BrowsingSettingsView()
                .tabItem { Label("浏览", systemImage: "rectangle.grid.1x2") }
                .tag(SettingsTab.browsing)
            CreationSettingsView()
                .tabItem { Label("压缩", systemImage: "shippingbox") }
                .tag(SettingsTab.creation)
            AboutView()
                .tabItem { Label("关于", systemImage: "info.circle") }
                .tag(SettingsTab.about)
        }
        .frame(width: 720, height: 540)
        .tint(Color.brandFill)
        .accentColor(Color.brandFill)
    }
}

private struct GeneralSettingsView: View {
    @EnvironmentObject private var store: ArchiveStore
    @EnvironmentObject private var settings: AppSettings
    @State private var cacheBytes: Int64?
    @State private var clearingCache = false

    var body: some View {
        Form {
            Section("外观") {
                Picker("外观", selection: $settings.appearance) {
                    ForEach(AppAppearance.allCases) { appearance in
                        Text(appearance.title).tag(appearance)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section("窗口") {
                Toggle("关闭最后一个窗口时退出 Openzip", isOn: $settings.quitOnLastWindowClose)
                    .toggleStyle(.switch)
            }

            Section {
                HStack(alignment: .center, spacing: 14) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("最近打开")
                        Text("最多保留 8 条本机路径，仅用于快速重新打开。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 12)
                    Button("清除最近记录") {
                        store.clearRecentArchives()
                    }
                    .disabled(store.recentArchives.isEmpty)
                }

                HStack(alignment: .center, spacing: 14) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("预览缓存")
                        Text("预览和缩略图的临时副本可能包含已解密内容，仅保存在本机。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 12)
                    Text(PreviewCache.label(for: cacheBytes))
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Button("清除预览缓存") {
                        clearingCache = true
                        Task {
                            await store.clearPreviewCache()
                            await refreshCacheSize()
                            clearingCache = false
                        }
                    }
                    .disabled(clearingCache || (cacheBytes ?? 0) == 0)
                }
            } header: {
                Text("数据与存储")
            } footer: {
                Text("清除预览缓存不会删除压缩包、最近记录或你的任何文件。")
            }
        }
        .formStyle(.grouped)
        .task { await refreshCacheSize() }
    }

    private func refreshCacheSize() async {
        let bytes = await Task.detached(priority: .utility) {
            PreviewCache.sizeInBytes()
        }.value
        cacheBytes = bytes
    }
}

private struct BrowsingSettingsView: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        Form {
            Section {
                Toggle("显示文件缩略图", isOn: $settings.showThumbnails)
                    .toggleStyle(.switch)
            } header: {
                Text("文件显示")
            } footer: {
                Text("开启后，图片、PDF、音视频、Office 文档和文本等可预览文件会显示真实缩略图；关闭后统一使用文件类型图标。")
            }

            Section {
                Picker("默认视图", selection: $settings.defaultViewMode) {
                    Text("列表").tag(BrowserViewMode.list)
                    Text("图标").tag(BrowserViewMode.icons)
                    Text("分栏").tag(BrowserViewMode.columns)
                }
                Picker("默认排序", selection: $settings.defaultSortField) {
                    Text("名称").tag(SortField.name)
                    Text("大小").tag(SortField.size)
                    Text("修改日期").tag(SortField.modified)
                }
                Toggle("升序排列", isOn: $settings.defaultSortAscending)
                    .toggleStyle(.switch)
                Toggle("打开压缩包时显示检查器", isOn: $settings.showInspectorOnOpen)
                    .toggleStyle(.switch)
            } header: {
                Text("默认布局")
            } footer: {
                Text("默认视图、排序和检查器设置会在下次启动或重新打开主窗口时生效；工具栏的临时切换不会改写这里的默认值。文件夹始终排在最前。")
            }
        }
        .formStyle(.grouped)
    }
}

private struct CreationSettingsView: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        Form {
            Section {
                Picker("默认格式", selection: $settings.defaultCreateFormat) {
                    ForEach(CreatedArchiveFormat.allCases) { format in
                        Text(format.title).tag(format)
                    }
                }
                Picker("默认压缩强度", selection: $settings.defaultCompressionLevel) {
                    ForEach(CompressionLevel.allCases) { level in
                        Text(level.title).tag(level)
                    }
                }
                Picker("默认分卷", selection: $settings.defaultVolumeMegabytes) {
                    Text("不分卷").tag(0)
                    ForEach(VolumeChoice.common) { choice in
                        Text(choice.title).tag(choice.megabytes)
                    }
                }
                .disabled(!settings.defaultCreateFormat.supportsVolumes)
            } header: {
                Text("新建压缩包默认值")
            } footer: {
                Text("这些值只作为新建压缩包面板的初始选项，每次仍可临时修改。TAR 与 TAR.GZ 不支持加密和分卷。Openzip 不会保存默认密码。")
            }

            Section("创建之后") {
                Toggle("自动打开新压缩包", isOn: $settings.autoOpenCreatedArchive)
                    .toggleStyle(.switch)
            }
        }
        .formStyle(.grouped)
    }
}

struct AboutView: View {
    @Environment(\.colorScheme) private var colorScheme

    private var versionLabel: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return version.map { "版本 \($0)" } ?? "开发预览"
    }

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
                .ignoresSafeArea()
            VStack(spacing: 0) {
                Spacer(minLength: 24)
                AppMark(size: 92)
                    .padding(.bottom, 16)
                Text("Openzip")
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                Text(versionLabel)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
                Text("把浏览、预览、解压和简单修改放进一个本机工作区。")
                    .font(.system(size: 13.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 36)
                    .padding(.top, 13)

                VStack(spacing: 0) {
                    aboutRow(label: "归档引擎", value: "7-Zip 26.00 · 混合开源许可")
                    Rectangle()
                        .fill(Color.primary.opacity(0.085))
                        .frame(height: 1)
                        .padding(.horizontal, 16)
                    aboutRow(label: "数据处理", value: "全部在本机完成")
                }
                .padding(.vertical, 2)
                .frame(width: 430)
                .background {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.07 : 0.045))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.075), lineWidth: 0.7)
                }
                .padding(.top, 24)

                Button("查看 7-Zip 许可") { openLicense() }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .padding(.top, 22)
                Spacer(minLength: 24)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func aboutRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .fontWeight(.medium)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
        }
        .font(.system(size: 12.5))
        .padding(.horizontal, 17)
        .frame(height: 39)
    }

    private func openLicense() {
        let candidates = [
            Bundle.main.resourceURL?.appendingPathComponent("7-Zip-License.txt"),
            Bundle.main.resourceURL?.appendingPathComponent("ThirdParty/7-Zip-License.txt"),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Vendor/7-Zip-License.txt")
        ].compactMap { $0 }
        if let url = candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }) {
            NSWorkspace.shared.open(url)
        }
    }
}
