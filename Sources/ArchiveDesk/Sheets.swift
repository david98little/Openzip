import AppKit
import ArchiveCore
import SwiftUI
import UniformTypeIdentifiers

struct PasswordSheet: View {
    @EnvironmentObject private var store: ArchiveStore
    let prompt: PasswordPrompt
    @State private var password = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Color.clear)
                        .frame(width: 46, height: 46)
                        .glassEffect(.regular.tint(Color.brand.opacity(0.18)).interactive(), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    Image(systemName: "lock.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(Color.brand)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(prompt.title)
                        .font(.system(size: 17, weight: .bold))
                    Text("只用于本次打开，不会保存到磁盘")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.bottom, 20)

            Text(prompt.message)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 16)

            SecureField("输入密码", text: $password)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .padding(.horizontal, 12)
                .frame(height: 40)
                .glassInset(radius: 13)
                .onSubmit(submit)

            Text("密码请使用英文字母、数字和符号。")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .padding(.top, 7)

            GlassEffectContainer(spacing: 8) {
                HStack {
                Spacer()
                Button("取消") { store.cancelPasswordPrompt() }
                    .buttonStyle(.glass(.regular.interactive())).controlSize(.small)
                    .keyboardShortcut(.cancelAction)
                Button("继续", action: submit)
                    .buttonStyle(.glassProminent).tint(Color.brandFill).controlSize(.small)
                    .keyboardShortcut(.defaultAction)
                    .disabled(password.isEmpty)
                }
            }
            .padding(.top, 24)
        }
        .padding(26)
        .frame(width: 448)
        .background(AppBackground())
    }

    private func submit() {
        guard !password.isEmpty else { return }
        store.submitPassword(password)
    }
}

struct CreateArchiveSheet: View {
    @EnvironmentObject private var store: ArchiveStore
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    @State private var sources: [URL] = []
    @State private var purpose: ArchivePurpose?
    @State private var format: CreatedArchiveFormat = .zip
    @State private var level: CompressionLevel = .balanced
    @State private var excludeMacMetadata = false
    @State private var windowsReport: WindowsFilenameReport?
    @State private var checkingWindowsNames = false
    @State private var usePassword = false
    @State private var password = ""
    @State private var passwordAgain = ""
    @State private var useVolumes = false
    @State private var volumeMegabytes = 512
    @State private var validationMessage: String?
    @State private var dropTargeted = false

    init() {
        let settings = AppSettings.shared
        let initialFormat = settings.defaultCreateFormat
        let initialLevel = settings.defaultCompressionLevel
        let initialPurpose: ArchivePurpose? = initialFormat == .zip && initialLevel == .balanced ? .universal : nil
        _purpose = State(initialValue: initialPurpose)
        _excludeMacMetadata = State(initialValue: initialPurpose?.excludesMacMetadata ?? false)
        _format = State(initialValue: initialFormat)
        _level = State(initialValue: initialLevel)
        let savedVolume = settings.defaultVolumeMegabytes
        _useVolumes = State(initialValue: savedVolume > 0 && settings.defaultCreateFormat.supportsVolumes)
        _volumeMegabytes = State(initialValue: savedVolume > 0 ? savedVolume : 512)
    }

    private var passwordsMismatch: Bool {
        usePassword && !password.isEmpty && password != passwordAgain
    }

    private var canCreate: Bool {
        guard !sources.isEmpty else { return false }
        guard !passwordsMismatch else { return false }
        if usePassword {
            return format.supportsEncryption && !password.isEmpty && password == passwordAgain
        }
        return true
    }

    var body: some View {
        VStack(spacing: 0) {
            sheetHeader
            CapsuleDivider()
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    purposeSection
                    sourcesSection
                    formatSection
                    compressionSection
                    overviewSection
                    securitySection
                }
                .padding(22)
            }
            CapsuleDivider()
            sheetFooter
        }
        .frame(width: 760, height: 770)
        .background(AppBackground())
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $dropTargeted) { providers in
            DroppedFileLoader.load(from: providers) { urls in
                addSources(urls)
            }
            return true
        }
        .onChange(of: format) { _, newValue in
            if !newValue.supportsEncryption { usePassword = false }
            if !newValue.supportsVolumes { useVolumes = false }
            validationMessage = nil
        }
        .task(id: windowsCheckID) {
            await refreshWindowsReport()
        }
    }

    private var sheetHeader: some View {
        HStack(spacing: 12) {
            AppMark(size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text("新建压缩包")
                    .font(.system(size: 18, weight: .bold))
                Text("选一个用途，或按需微调格式、压缩强度与保护方式")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            IconButton(symbol: "xmark", help: "关闭") { dismiss() }
        }
        .padding(.horizontal, 22)
        .frame(height: 72)
    }

    private var purposeSection: some View {
        SheetSection(title: "这个压缩包将用于什么？", subtitle: "用途只提供推荐的初始设置，之后仍可自由调整") {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 8) {
                    ForEach(ArchivePurpose.allCases) { choice in
                        purposeCard(choice)
                    }
                }
                HStack(alignment: .top, spacing: 7) {
                    Image(systemName: purpose == nil ? "slider.horizontal.3" : "checkmark.seal.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(purpose == nil ? Color.secondary : Color.brand)
                        .padding(.top, 1)
                    Text(purpose?.detail ?? "自定义设置：当前组合不属于任何预设，可以在下方继续微调。")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 2)
                windowsCompatibilityNotice
            }
        }
    }

    private func purposeCard(_ choice: ArchivePurpose) -> some View {
        let selected = purpose == choice
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return Button {
            applyPurpose(choice)
        } label: {
            VStack(spacing: 5) {
                Image(systemName: choice.symbol)
                    .font(.system(size: 17, weight: .semibold))
                    .frame(height: 21)
                Text(choice.title)
                    .font(.system(size: 12.5, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.86)
                Text(choice.shortDetail)
                    .font(.system(size: 9.8, weight: .medium))
                    .lineSpacing(1)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .opacity(selected ? 0.88 : 0.64)
            }
            .foregroundStyle(selected ? Color.white : Color.primary.opacity(0.82))
            .frame(maxWidth: .infinity)
            .frame(height: 91)
            .padding(.horizontal, 4)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .glassEffect(
            selected
                ? .regular.tint(Color.brandFill.opacity(0.94)).interactive()
                : .regular.interactive(),
            in: shape
        )
        .overlay {
            shape.strokeBorder(
                LinearGradient(
                    colors: selected
                        ? [Color.white.opacity(0.60), Color.white.opacity(0.10)]
                        : [Color.white.opacity(0.62), Color.primary.opacity(0.055)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: selected ? 1.0 : 0.8
            )
            .allowsHitTesting(false)
        }
        .shadow(color: selected ? Color.brand.opacity(0.28) : Color.black.opacity(0.04), radius: selected ? 9 : 4, y: selected ? 4 : 2)
        .help("\(choice.title)：\(choice.detail)")
        .accessibilityLabel("用途：\(choice.title)，\(choice.shortDetail)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private var windowsCompatibilityNotice: some View {
        if purpose == .windows {
            if checkingWindowsNames {
                HStack(spacing: 7) {
                    ProgressView().controlSize(.mini)
                    Text("正在检查文件名与 Windows 的兼容性…")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 2)
            } else if let report = windowsReport, !sources.isEmpty {
                if report.totalIssueCount > 0 {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 7) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.orange)
                            Text("发现 \(report.totalIssueCount) 处可能不兼容 Windows 的文件名")
                                .font(.system(size: 11.8, weight: .semibold))
                                .foregroundStyle(Color.primary.opacity(0.88))
                            Spacer(minLength: 0)
                        }
                        ForEach(report.issues.prefix(3)) { issue in
                            HStack(alignment: .top, spacing: 5) {
                                Circle().fill(Color.orange.opacity(0.72)).frame(width: 3.5, height: 3.5).offset(y: 4)
                                Text(issue.path)
                                    .font(.system(size: 10.8, weight: .medium))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Text("— \(issue.reason)")
                                    .font(.system(size: 10.8))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        if report.totalIssueCount > report.issues.prefix(3).count {
                            Text("另有 \(report.totalIssueCount - report.issues.prefix(3).count) 处，建议先重命名原文件再压缩。仍可继续创建。")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        } else {
                            Text("建议先重命名原文件再压缩；也可以继续创建，但对方解压时可能遇到异常。")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(11)
                    .background(Color.orange.opacity(0.085), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.orange.opacity(0.24), lineWidth: 0.8))
                } else if report.checkedCount > 0 {
                    Label("已检查 \(report.checkedCount) 个文件与文件夹名称，未发现 Windows 兼容性问题", systemImage: "checkmark.shield.fill")
                        .font(.system(size: 11.2, weight: .medium))
                        .foregroundStyle(Color(red: 0.10, green: 0.55, blue: 0.36))
                        .padding(.horizontal, 2)
                }
            }
        }
    }

    private var overviewSection: some View {
        SheetSection(title: "压缩包概览", subtitle: purpose?.title ?? "自定义设置") {
            VStack(spacing: 0) {
                overviewRow(label: "格式", value: format.title + " · " + format.detail)
                CapsuleDivider()
                overviewRow(label: "压缩强度", value: level.title + " · " + level.detail)
                CapsuleDivider()
                SheetSettingToggle(
                    title: "清理 macOS 辅助文件",
                    detail: "移除 .DS_Store、._*、__MACOSX、Thumbs.db 等跨平台干扰项",
                    isOn: Binding(
                        get: { excludeMacMetadata },
                        set: { newValue in
                            excludeMacMetadata = newValue
                            purpose = nil
                        }
                    )
                )
            }
            .padding(.horizontal, 12)
            .glassInset(radius: 15)
        }
    }

    private func overviewRow(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.system(size: 11.8, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 74, alignment: .leading)
            Spacer(minLength: 4)
            Text(value)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.primary.opacity(0.86))
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
        }
        .padding(.vertical, 10)
    }

    private var sourcesSection: some View {
        SheetSection(title: "要压缩的内容", subtitle: sources.isEmpty ? "可以一次选择多个文件，也可以加入整个文件夹" : "已选择 \(sources.count) 项，原始文件会保留") {
            VStack(spacing: 10) {
                if sources.isEmpty {
                    Button {
                        chooseFiles()
                    } label: {
                        VStack(spacing: 9) {
                            Image(systemName: dropTargeted ? "arrow.down.circle.fill" : "plus.circle.fill")
                                .font(.system(size: 28, weight: .medium))
                                .foregroundStyle(Color.brand)
                            Text(dropTargeted ? "松开即可加入" : "点击选择文件，或把文件和文件夹拖到这里")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.primary)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 96)
                        .glassEffect(
                            .regular.tint(Color.brand.opacity(dropTargeted ? 0.17 : 0.06)).interactive(),
                            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                        )
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.brand.opacity(dropTargeted ? 0.62 : 0.30), style: StrokeStyle(lineWidth: 1.2, dash: [6, 5])))
                    }
                    .buttonStyle(.plain)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(sources.enumerated()), id: \.element) { index, url in
                            SourceRow(url: url) { remove(url) }
                            if index < sources.count - 1 { CapsuleDivider() }
                        }
                    }
                    .padding(.horizontal, 11)
                    .glassInset(radius: 14)
                }

                HStack(spacing: 9) {
                    Button {
                        chooseFiles()
                    } label: {
                        Label("添加文件", systemImage: "doc.badge.plus")
                    }
                    .buttonStyle(.glass(.regular.interactive())).controlSize(.small)
                    Button {
                        chooseFolders()
                    } label: {
                        Label("添加文件夹", systemImage: "folder.badge.plus")
                    }
                    .buttonStyle(.glass(.regular.interactive())).controlSize(.small)
                    Spacer()
                    if !sources.isEmpty {
                        Button("清空") { sources.removeAll() }
                            .buttonStyle(.plain)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var formatSection: some View {
        SheetSection(title: "格式", subtitle: "发给不同的人，可以选不同的打包方式") {
            HStack(spacing: 10) {
                ForEach(CreatedArchiveFormat.allCases) { choice in
                    Button {
                        if choice != format {
                            purpose = nil
                            format = choice
                        }
                    } label: {
                        VStack(spacing: 5) {
                            Text(choice.title)
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                            Text(choice.detail)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 66)
                        .glassEffect(
                            format == choice
                                ? .regular.tint(Color.brand.opacity(0.15)).interactive()
                                : .regular.interactive(),
                            in: RoundedRectangle(cornerRadius: 17, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 17, style: .continuous)
                                .strokeBorder(format == choice ? Color.brand.opacity(0.58) : Color.clear, lineWidth: 1.4)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(format == choice ? .isSelected : [])
                }
            }
        }
    }

    private var compressionSection: some View {
        SheetSection(title: "压缩强度", subtitle: level.detail) {
            HStack(spacing: 8) {
                ForEach(CompressionLevel.allCases) { choice in
                    Button {
                        if choice != level {
                            purpose = nil
                            level = choice
                        }
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: levelSymbol(choice))
                                .font(.system(size: 15, weight: .semibold))
                            Text(choice.title)
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(level == choice ? Color.brand : Color.primary.opacity(0.72))
                        .frame(maxWidth: .infinity)
                        .frame(height: 58)
                        .glassEffect(
                            level == choice
                                ? .regular.tint(Color.brand.opacity(0.15)).interactive()
                                : .regular.interactive(),
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(level == choice ? Color.brand.opacity(0.55) : Color.clear, lineWidth: 1.2)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(level == choice ? .isSelected : [])
                }
            }
        }
    }

    private var securitySection: some View {
        let passwordDetail = format == .zip ? "采用 ZIP AES-256 加密" : (format == .sevenZip ? "同时保护文件名和内容" : "此格式不支持加密")
        return SheetSection(title: "保护与拆分", subtitle: format.supportsEncryption ? "密码只随压缩包保存，Openzip 不会另外记录" : "\(format.title) 适合交换归档，暂不支持密码和分卷") {
            VStack(alignment: .leading, spacing: 0) {
                SheetSettingToggle(
                    title: "用密码保护内容",
                    detail: passwordDetail,
                    isOn: $usePassword,
                    disabled: !format.supportsEncryption
                )

                if usePassword {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            SecureField("输入密码", text: $password)
                                .textFieldStyle(.plain)
                                .padding(.horizontal, 10)
                                .frame(height: 36)
                                .glassInset(radius: 11)
                            SecureField("再输入一次", text: $passwordAgain)
                                .textFieldStyle(.plain)
                                .padding(.horizontal, 10)
                                .frame(height: 36)
                                .glassInset(radius: 11)
                        }
                        Text("密码请使用英文字母、数字和符号。")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if passwordsMismatch {
                            Text("两次输入的密码不一样")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.red)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.bottom, 12)
                }

                CapsuleDivider()

                SheetSettingToggle(
                    title: "拆成多个分卷",
                    detail: "适合网盘、聊天或邮件的大小限制",
                    isOn: $useVolumes,
                    disabled: !format.supportsVolumes
                )

                if useVolumes && format.supportsVolumes {
                    Picker("每个分卷的大小", selection: $volumeMegabytes) {
                        ForEach(VolumeChoice.common) { choice in
                            Text(choice.title).tag(choice.megabytes)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.top, 2)
                    .padding(.bottom, 12)
                }
            }
            .padding(.horizontal, 12)
            .glassInset(radius: 15)
        }
    }

    private var sheetFooter: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                if let validationMessage {
                    Text(validationMessage)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.red)
                } else {
                    Text("压缩完成后会保留原始文件")
                        .font(.system(size: 12, weight: .medium))
                    Text(settings.autoOpenCreatedArchive ? "保存后会自动打开新压缩包" : "保存后不会自动打开新压缩包")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button("取消") { dismiss() }
                        .buttonStyle(.glass(.regular.interactive())).controlSize(.large)
                        .keyboardShortcut(.cancelAction)
                    Button {
                        create()
                    } label: {
                        Label("选择位置并创建…", systemImage: "shippingbox.and.arrow.backward.fill")
                    }
                    .buttonStyle(.glassProminent).tint(Color.brandFill).controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canCreate)
                }
            }
        }
        .padding(.horizontal, 22)
        .frame(height: 76)
    }

    private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.title = "添加要压缩的文件"
        panel.prompt = "添加"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { addSources(panel.urls) }
    }

    private func chooseFolders() {
        let panel = NSOpenPanel()
        panel.title = "添加要压缩的文件夹"
        panel.prompt = "添加"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = false
        if panel.runModal() == .OK { addSources(panel.urls) }
    }

    private func addSources(_ urls: [URL]) {
        for url in urls {
            let normalized = url.standardizedFileURL
            if !sources.contains(normalized) { sources.append(normalized) }
        }
        validationMessage = nil
    }

    private func remove(_ url: URL) {
        sources.removeAll { $0 == url }
    }

    private func levelSymbol(_ choice: CompressionLevel) -> String {
        switch choice {
        case .store: return "shippingbox"
        case .fast: return "hare.fill"
        case .balanced: return "scalemass.fill"
        case .maximum: return "tortoise.fill"
        }
    }

    private var windowsCheckID: String {
        let mode = purpose == .windows ? "windows" : "other"
        return mode + "|" + sources.map(\.path).joined(separator: "\u{1F}")
    }

    private func applyPurpose(_ choice: ArchivePurpose) {
        withAnimation(.snappy(duration: 0.22)) {
            purpose = choice
            format = choice.recommendedFormat
            level = choice.recommendedLevel
            excludeMacMetadata = choice.excludesMacMetadata
        }
        validationMessage = nil
    }

    @MainActor
    private func refreshWindowsReport() async {
        guard purpose == .windows, !sources.isEmpty else {
            windowsReport = nil
            checkingWindowsNames = false
            return
        }
        let urls = sources
        checkingWindowsNames = true
        let report = await Task.detached(priority: .utility) {
            WindowsFilenameCompatibility.check(urls: urls)
        }.value
        guard !Task.isCancelled else { return }
        windowsReport = report
        checkingWindowsNames = false
    }

    private func create() {
        guard canCreate else { return }
        if usePassword && password != passwordAgain {
            validationMessage = "两次输入的密码不一样"
            return
        }
        let panel = NSSavePanel()
        panel.title = "保存压缩包"
        panel.prompt = "创建"
        panel.canCreateDirectories = true
        let suffix = "." + format.filenameExtension
        let base = (sources.first?.lastPathComponent ?? "我的归档") as NSString
        let stem = base.deletingPathExtension.isEmpty ? "我的归档" : base.deletingPathExtension
        panel.nameFieldStringValue = stem + suffix
        guard panel.runModal() == .OK, var destination = panel.url else { return }
        if !destination.lastPathComponent.lowercased().hasSuffix(suffix.lowercased()) {
            destination = URL(fileURLWithPath: destination.path + suffix)
        }
        let configuration = NewArchiveConfiguration(
            sources: sources,
            destination: destination,
            format: format,
            level: level,
            password: usePassword ? password : nil,
            volumeMegabytes: useVolumes && format.supportsVolumes ? volumeMegabytes : nil,
            excludeMacMetadata: excludeMacMetadata
        )
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            store.createArchive(configuration)
        }
    }
}

struct SheetSection<Content: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 13, weight: .bold))
                Spacer()
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            content
        }
        .padding(16)
        .glassSurface(radius: 23)
    }
}

/// One switch row shared by every sheet setting group. The title block is
/// always leading-aligned and the control always occupies the trailing slot;
/// native `Toggle` label layout must not decide horizontal placement.
private struct SheetSettingToggle: View {
    let title: String
    let detail: String
    @Binding var isOn: Bool
    var disabled = false

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.3, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(detail)
                    .font(.system(size: 10.6))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(Color.brandFill)
                .disabled(disabled)
        }
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SourceRow: View {
    let url: URL
    let onRemove: () -> Void

    private var isDirectory: Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
    }

    var body: some View {
        HStack(spacing: 10) {
            FileGlyph(entry: ArchiveEntry(path: url.lastPathComponent, isDirectory: isDirectory), size: 27)
            VStack(alignment: .leading, spacing: 2) {
                Text(url.lastPathComponent)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(url.deletingLastPathComponent().path)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            IconButton(symbol: "xmark", help: "移除", diameter: 28) {
                onRemove()
            }
        }
        .frame(height: 48)
    }
}

enum DroppedFileLoader {
    static func load(from providers: [NSItemProvider], completion: @escaping ([URL]) -> Void) {
        let group = DispatchGroup()
        let lock = NSLock()
        var urls: [URL] = []
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            group.enter()
            provider.loadObject(ofClass: NSURL.self) { object, _ in
                defer { group.leave() }
                if let nsURL = object as? NSURL {
                    lock.lock()
                    urls.append(nsURL as URL)
                    lock.unlock()
                }
            }
        }
        group.notify(queue: .main) {
            completion(urls)
        }
    }
}
