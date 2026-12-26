# 第三方组件与许可声明

Openzip 的原创源代码、文档与 OZ 图标资产采用 [MIT 许可证](LICENSE)。下列第三方组件、系统框架和工具不因项目使用 MIT 许可证而改变其原有许可；MIT 许可不覆盖 `Vendor/` 中的第三方文件。

## 随项目分发的 7-Zip 26.00

- **组件**：7-Zip 命令行引擎 `7zz`，路径 `Vendor/7zz`，Mach-O 通用二进制，包含 x86_64 与 arm64 架构。运行 `Vendor/7zz i` 报告 `7-Zip (z) 26.00`、构建日期 `2026-02-12`。
- **原始分发文件校验值（SHA-256）**：`a00f6d085a82a95f6dfc69ea150e05234a12b6d5d134325dddb964cae6817488`。2026-12-22 从 7-Zip 官网取得 `7z2600-mac.tar.xz`（SHA-256 `8a2ea734b52b2cb7d568f5f13e0a137bea3004b221bdbee53197728a9051c849`，通过 `xz -t`），流式比对确认其中 `7zz` 与 `License.txt` 分别和 `Vendor/7zz`、`Vendor/7-Zip-License.txt` 逐字节相同；该临时核验档不随项目保存。安装副本会因重新签名而具有不同哈希。
- **使用方式**：主应用通过独立子进程调用引擎；系统快速查看扩展使用进程内 `NativeArchiveReader`，不调用该二进制。`ArchiveService.engineURL()` 在运行时还可能采用环境变量覆盖或本机其它候选路径，见 [SECURITY.md](SECURITY.md)。
- **版权**：7-Zip Copyright (C) 1999-2026 Igor Pavlov；其中包含的其他组件版权归属见上游许可文件。
- **实际许可**：这是**混合许可**。大部分代码为 GNU LGPL（2.1 或更高版本），部分为带 unRAR 限制的 GNU LGPL，部分为 BSD 3-Clause 或 BSD 2-Clause。应用“关于”页以“混合开源许可”作摘要；具体权利义务以本声明、上游许可文件与所附完整许可证正文为准。

### 许可文本、对应源码与修改说明

- [`Vendor/7-Zip-License.txt`](Vendor/7-Zip-License.txt) 是上游随包的许可说明，包含混合许可声明、BSD 3-Clause、BSD 2-Clause 与 unRAR 限制。它本身不是 GNU LGPL 的完整正文。
- [`Vendor/LGPL-2.1.txt`](Vendor/LGPL-2.1.txt) 是 GNU 官方发布的 **GNU Lesser General Public License Version 2.1** 完整正文，于 2026-12-22 取自 <https://www.gnu.org/licenses/old-licenses/lgpl-2.1.txt>，SHA-256 为 `20e50fe7aae3e56378ebf0417d9de904f55a0e61e4df315333e632a4d3555d95`。该文件准许原文复制与分发。
- [`Vendor/7-Zip-26.00-src.tar.xz`](Vendor/7-Zip-26.00-src.tar.xz) 是官方发布的 **7-Zip 26.00 对应源码归档**，从 <https://www.7-zip.org/a/7z2600-src.tar.xz> 下载于 2026-12-22，大小 1.5 MiB，SHA-256 为 `3e596155744af055a77fc433c703d54e3ea9212246287b5b1436a6beac060f16`。归档通过 `xz -t` 完整性检查；只读查看其中的 `C/7zVersion.h` 显示版本 `26.00`、日期 `2026-02-12`。归档保留上游的 `DOC/License.txt`、`DOC/copying.txt`、`DOC/unRarLicense.txt` 等原始文件。项目工具不执行该源码归档，它供审阅、重建及履行源码提供义务使用。
- **关于重新签名**：`Scripts/install_local.sh` 会把应用内副本 `Contents/Resources/7zz` 重新做 ad-hoc 签名，以便统一本机安装校验。仓库中的原始二进制与安装后的副本哈希不同（已核验安装副本 SHA-256 前缀为 `509890a8b0b4`）；项目没有记录对 7-Zip 源码的功能补丁，签名封装的变更不应被理解为上游对 Openzip 的认可。
- 自 **0.4.4（build 23）** 起，发布包在应用 `Contents/Resources/` 内嵌 MIT `LICENSE`、本声明、完整 `LGPL-2.1.txt`、上游 `7-Zip-License.txt` 与对应的 `7-Zip-26.00-src.tar.xz`，并随发布附件提供第三方源码副本。更早的本地 0.4.0–0.4.3 构建只内嵌了上游许可说明；如你持有这些旧包，请以包含完整材料的 0.4.4 或更新版本替代。离线分发时，接收者可从应用内或随附附件取得对应源码；有疑问时请咨询专业法律人士。

上游链接：<https://www.7-zip.org/> · 官方下载页：<https://www.7-zip.org/download.html>。Openzip 与 7-Zip 项目及 Igor Pavlov 没有隶属或背书关系；“7-Zip”等名称仅用于说明组件来源。

## Apple 系统框架

主体使用 macOS SDK 中的 SwiftUI、AppKit、Foundation、Quick Look、PDFKit、AVFoundation、CoreText 等 Apple 框架；主应用的缩略图与文档预览使用 `QuickLookThumbnailing`，快速查看扩展使用系统 Quick Look 宿主与沙箱，部分共享原生读取器使用系统 `zlib`。这些框架和动态库由操作系统或 Xcode 提供，没有作为独立文件在仓库中再分发，其使用受 Apple 的 SDK 与平台条款约束。

这些系统服务可能读取用户明确选择的本地文件并生成缩略图、预览、系统日志或缓存；相关行为受 macOS 与 Apple 政策约束，不属于 Openzip 的 MIT 许可范围，也不由本项目服务器处理。

## 仅用于开发的工具与素材

- **XcodeGen**：按 `project.yml` 生成 Xcode 工程，不是应用运行时依赖。
- **Python、Pillow 与 NumPy**：仅用于可选地重新生成 `Assets/` 下的应用图标和菜单栏模板图。脚本不随应用运行；这三个工具及其依赖不随 Openzip 分发，适用各自许可。
- 运行 `swift build` 与 `swift test` 使用的 Swift 工具链、Xcode 与 macOS SDK 由 Apple 提供。
- `Scripts/` 还会调用系统开发工具，如 `xcodebuild`、`ditto`、`codesign`、`hdiutil`、`unzip`、`mktemp`、`awk` 等；它们不被打入应用。准备第三方材料时另行使用 `tar` 查看归档、`xz -t` 校验压缩完整性，这不是应用或打包脚本的运行时依赖。

## 项目源码依赖与原创图标

`Package.swift` 没有声明第三方 Swift Package 依赖；应用也未集成崩溃收集、广告、分析、自动更新或云服务 SDK。`Vendor/7zz` 是唯一随仓库和应用分发的第三方可执行组件。

**OZ 字标为项目作者原创。** `Assets/oz-icon-master.png` 保存原创字标母版，`Assets/make_icon.py` 与 `Assets/make_menubar_icon.py` 由此生成 Apple 蓝应用图标、各尺寸 `.icns`、菜单栏模板图与预览成品。作者已确认该原创归属；上述原创图标资产与项目源码、文档一并按 [MIT 许可证](LICENSE) 提供，可在遵守该许可证的前提下使用、修改与再分发。

MIT 许可只处理版权授权，不自动授予商标权或表示其他主体对该原创标识的认可；如将 Openzip 或 OZ 用于商业品牌，建议自行确认在目标市场的名称可用性。

我们尊重第三方权利。如你认为某个文件的权利归属被遗漏或误标，请通过仓库维护者的私下渠道联系并提供具体文件与依据；不要在公开 issue 中披露第三方个人信息。
