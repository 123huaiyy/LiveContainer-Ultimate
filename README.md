# LiveContainer 3.8.14 Ultimate（三合一增强版）

<p align="center">
  <strong>LiveContainer 3.8.14 + 补丁版 SideStore 0.7.0 + 内置 StikDebug 3.2.2 / StikJIT 2.0.1 三合一单槽位增强版</strong>
</p>

<p align="center">
  <a href="https://github.com/123huaiyy/LiveContainer-Ultimate/releases/latest">
    <img src="https://img.shields.io/github/v/release/123huaiyy/LiveContainer-Ultimate?label=%E6%9C%80%E6%96%B0%E5%8F%91%E8%A1%8C%E7%89%88&color=2ea44f" alt="Latest Release" />
  </a>
  <a href="https://github.com/123huaiyy/LiveContainer-Ultimate/releases/latest">
    <img src="https://img.shields.io/github/downloads/123huaiyy/LiveContainer-Ultimate/total?label=%E6%80%BB%E4%B8%8B%E8%BD%BD%E9%87%8F&color=007ec6" alt="Downloads" />
  </a>
  <img src="https://img.shields.io/badge/iOS-17.4%20~%2026%20%2F%2027-blueviolet" alt="iOS Support" />
  <a href="./LICENSE">
    <img src="https://img.shields.io/badge/License-AGPL--3.0-orange" alt="AGPL-3.0" />
  </a>
</p>

基于官方 **LiveContainer 3.8.14 (`f7965ef`)**、源码补丁版 **SideStore `0.7.0+044bd72a`**（`SideSign@752d1ef6`）与 **StikDebug `3.2.2` / StikJIT `2.0.1`** 源码级深度整合，仅占用 **1 个免费开发者侧载 App 名额**，**零额外 App ID 消耗**，面向大型 iOS 移植游戏与模拟器打造一站式安装、自签、高内存保留、游戏模式与内置 JIT 体验。

---

## 立即下载（Downloads）

前往 [**Releases 页面**](https://github.com/123huaiyy/LiveContainer-Ultimate/releases/tag/v3.8.14-ultimate) 或直接点击下方链接下载（均由 GitHub Actions `Xcode 27.2 / iOS 27.2 SDK` 源码编译并通过结构与签名自动化取证校验）：

| 版本 | 文件大小 | 定位与适用场景 | 直接下载 |
| :--- | :---: | :--- | :---: |
| **Ultimate 主力版（推荐）** | `42.29 MB` | **三合一全功能版**：LiveContainer 3.8.14 + 汉化补丁版 SideStore + 完整内置 StikDebug 3.2.2 & 无头 StikJIT 2.0.1 + 代理回环优先 / LocalDevVPN 兜底 + 一键刷新 SideStore + 本机无线自配对 + 游戏模式 + 三项内存权限保留 | [下载 Ultimate.ipa](https://github.com/123huaiyy/LiveContainer-Ultimate/releases/download/v3.8.14-ultimate/LiveContainer-SideStore-3.8.14-Ultimate.ipa) |
| **Performance 精简备用版** | `23.85 MB` | **无内置 JIT 稳定版**：完整剥离内置 StikDebug/StikJIT 框架，保留汉化补丁版 SideStore、代理回环优先与一键刷新、内存权限补丁、系统游戏模式与性能诊断中心，适合搭配外置 StikDebug 或作为回退版本 | [下载 Performance.ipa](https://github.com/123huaiyy/LiveContainer-Ultimate/releases/download/v3.8.14-ultimate/LiveContainer-SideStore-3.8.14-Performance.ipa) |
| **Ultimate Debug 调试版** | `42.29 MB` | **排错专用版**：功能与 Ultimate 版完全一致，额外开启脱敏详细调试日志（`LC_ULTIMATE_DEBUG=1`），便于定位启动、回环、配对、DDI 或内存异常 | [下载 Ultimate-Debug.ipa](https://github.com/123huaiyy/LiveContainer-Ultimate/releases/download/v3.8.14-ultimate/LiveContainer-SideStore-3.8.14-Ultimate-Debug.ipa) |
| **SHA-256 校验清单** | `339 B` | 三个版本 IPA 的 SHA-256 完整性校验文件 | [下载 SHA256SUMS.txt](https://github.com/123huaiyy/LiveContainer-Ultimate/releases/download/v3.8.14-ultimate/SHA256SUMS.txt) |

---

## 核心特性

### 1. 真正三合一，零额外 App ID 消耗
- **单 App 槽位**：将 **LiveContainer 3.8.14** + **SideStore 0.7.0** + **StikDebug 3.2.2 / StikJIT 2.0.1** 整合为单个 IPA，免费个人 Apple ID 只需占用 1 个应用槽位。
- **零新增扩展**：复用原版既有的 `LiveProcess.appex` 承载辅助进程，严格保持原版 4 个 `.appex`（共 5 个 App ID），且完整保留原始 Bundle ID `com.kdt.livecontainer`，支持从原版 LiveContainer+SideStore 无损覆盖升级。

### 2. 双引擎内置 JIT（StikDebug 3.2.2 + StikJIT 2.0.1）
- **完整内置 StikDebug 3.2.2**（`Frameworks/StikDebugApp.framework`）：可在「性能与 JIT 中心」或首页以多任务浮窗 / 单任务模式直接启动完整 StikDebug，亦作为 Ultimate 默认内置 JIT 引擎；`TweakLoader` 自动拦截 Guest 应用发出的 `stikdebug://` / `stikjit://` 协议并无缝交由内置引擎处理。
- **无头内置 StikJIT 2.0.1**（`StikJITHeadless.framework`）：支持 iOS 17.4 ~ iOS 26/27（含最新 5 文件 Cryptex DDI 格式），事件回调驱动、零固定 `sleep` 等待、启用完 `CS_DEBUGGED` 后辅助进程立即退出释放资源。
- **丰富的脚本支持与兼容层**：支持按游戏独立设置 JIT 脚本（自动匹配 / 无脚本 / `universal.js` / `legacy.js` / `Geode.js` / `maciOS.js` / `.js` 文件导入与内置代码编辑器），并为无头引擎补齐 `hasTXM` / `resume_app` StikDebug JS API 兼容层与通用 `vAttach` 唤醒。
- **本地回环优先 + LocalDevVPN 自动兜底**：采用 **UDP 回环 + TCP `10.7.0.1:62078` 真实 `lockdownd` 握手**双重实测（零误报）。代理软件（ClashMi / Mihomo / Stash / Karing / Loon / Shadowrocket 等）已配好 `10.7.0.1` 本地回环时，直接开启 JIT 或刷新 SideStore，**绝不打断正在运行的加速器**；仅当回环未通时才自动调用 LocalDevVPN 兜底，连接返回后零延迟继续。可在设置中自由切换「自动：回环优先 + LocalDevVPN 兜底（默认）」「仅代理本地回环」「仅 LocalDevVPN」。

### 3. 一键检测回环刷新 SideStore + 内置 SideStore 简体中文汉化
- **一键刷新全部应用（`sidestore://refreshall`）**：为内置 SideStore 0.7.0 新增 `sidestore://refreshall` 深度链接，可在 LiveContainer **首页左上角 SideStore 图标长按菜单**、**设置页顶部**或**性能与 JIT 中心**一键触发——先检测本地回环，能通直接进入 SideStore 自动刷新全部应用；不通则自动拉起 LocalDevVPN 兜底，返回后自动开始刷新。
- **内置 SideStore 简体中文汉化（`zh-Hans`）**：完整打包 `zh-Hans.lproj`（涵盖 555/555 全部 `NSLocalizedString` + 518 条 SwiftUI 文本 + 6 个 Storyboard/XIB 共 1,170 条简体中文翻译，通过 `plutil -lint` 校验），中文 iOS 自动生效，英文系统保持原版英文。
- **内置「本地回环检测与代理共存 / 纯流量指南」**：提供实时四项回环探测、ClashMi / Mihomo / Stash / Karing / Loon / Shadowrocket 本地回环配置一键复制，以及纯蜂窝流量下的「蜂窝网络刷新」/ 飞行模式 / 热点使用说明。

### 4. 原生本机无线自配对（`StikPairFFI`）
- 内置基于 Rust 编译的 `StikPairFFI.xcframework`，支持在 iOS 26 / 27 设备端 **免电脑、免额外 App** 完成无线自配对，自动生成合法 **RemotePairing** 配对文件并一键同步至内置 SideStore，还可直接分享导出给 LocalDevVPN。
- 同时支持自动扫描复用内置 SideStore 配对文件及手动导入 `.plist` / `.mobiledevicepairing`。

### 5. 三项内存权限源码级保留 + 免费账号优雅回退
- 针对以下三项内核内存能力进行源码级增强：
  - `com.apple.developer.kernel.increased-memory-limit`
  - `com.apple.developer.kernel.extended-virtual-addressing`
  - `com.apple.developer.kernel.increased-debugging-memory-limit`
- **SideSign 补丁**（源码级移植 `cb93ka/SideSign@31fc678b` 至 `SideSign@752d1ef6`）：仅在描述文件（`embedded.mobileprovision`）实际授权时于代码签名阶段保留上述权限，绝不伪造未授权权限。
- **免费账号两级回退补丁**（`FetchProvisioningProfilesOperation.swift`）：重签、刷新、更新时优先保留 Apple Portal 已开启的能力；若免费账号被 Portal 拒绝某项可选能力，自动优雅降级重试，避免安装或 7 天刷新报错。

### 6. 系统游戏模式（Game Mode）与「性能与 JIT 中心」
- 主程序与 `LiveProcess` 均已按规范配置 `LSSupportsGameMode`、`GCSupportsGameMode`、`public.app-category.games`，保留 ProMotion 按需高刷（`CADisableMinimumFrameDurationOnPhone = true`）。
- 设置页顶部内置 **「性能与 JIT 中心」**：实时显示物理内存 / 进程实际占用 / Jetsam 剩余估算、三层内存权限核对（签名 vs 描述文件）、配对与 DDI 检测/准备/缓存重置、全局脚本集中管理以及一键导出脱敏诊断报告。

---

## 快速安装指南

> 完整图文步骤与排错说明请查阅 `docs/` 目录下的详细文档：
> - [安装、升级与安全回退教程](docs/安装教程.md)
> - [内置 JIT、本机无线自配对与脚本配置教程](docs/JIT配置教程.md)
> - [三项内存权限原理与真机核对教程](docs/内存权限验证教程.md)
> - [修改前后对比与编译取证报告](docs/修改前后对比与编译测试报告.md)

1. **下载 IPA**：推荐下载 [`LiveContainer-SideStore-3.8.14-Ultimate.ipa`](https://github.com/123huaiyy/LiveContainer-Ultimate/releases/download/v3.8.14-ultimate/LiveContainer-SideStore-3.8.14-Ultimate.ipa)。
2. **安装 / 覆盖升级**：
   - 已有原版 LiveContainer+SideStore 的用户，直接通过内置 SideStore 导入本 IPA 覆盖安装即可（**不会丢失已安装游戏、存档、容器与插件**）。
   - 全新安装用户可通过电脑端 AltServer 侧载，随后在内置 SideStore 中执行一次刷新。
   - **关键提示**：安装或刷新时若弹窗提示是否保留扩展，**务必选择「保留扩展（Keep App Extensions）」**，否则内置 StikJIT 辅助进程无法运行。
3. **首次配置**：
   - 前往系统 **设置 → 隐私与安全性 → 开发者模式** 确保已开启。
   - 打开 LiveContainer → **设置 → 性能与 JIT 中心**：完成配对文件复用或「本机无线自配对」，安装并测试 **LocalDevVPN**，点击一次「从内置 SideStore 刷新证书」以同步 JITLess 签名证书。
4. **安全回退**：如在特定测试版系统遇到内置 JIT 异常，可随时在「设置 → JIT」中切回外置 `StikDebug`，或直接覆盖安装 `Performance.ipa`，全部数据无损保留。

---

## 搭配推荐模块（可选）

可配合放置于 LiveContainer `Tweaks/` 目录的独立美化与 Mod 管理模块使用：
- [**LCAnimeTheme**](https://github.com/123huaiyy/LCAnimeTheme) — LiveContainer 二次元液态玻璃全局美化模块（内置顶栏 `⚡ JIT` 快捷开关面板、看板娘、动态壁纸、主题包导入导出）
- [**LCModHub**](https://github.com/123huaiyy/LCModHub) — LiveContainer 通用游戏 Mod 与 Steam 创意工坊管理模块

---

## 从源码自行构建

本仓库内置完整 GitHub Actions 云端构建流水线（[`.github/workflows/build-ultimate.yml`](.github/workflows/build-ultimate.yml)），会自动拉取上游依赖、应用 `SideStorePatches/` 补丁、编译 `StikPairFFI` Rust XCFramework、打包三个版本 IPA 并执行 [`scripts/verify_ipas.py`](scripts/verify_ipas.py) 二进制取证校验：
1. Fork 本仓库。
2. 在仓库的 **Actions → Build LiveContainer 3.8.14 Ultimate (3 Editions)** 中点击 **Run workflow** 即可自动生成全部三个版本 IPA 及 `SHA256SUMS.txt`。

---

## 致谢与开源协议

本项目基于以下优秀开源项目构建与整合，特此致谢：
- [LiveContainer](https://github.com/LiveContainer/LiveContainer)（AGPL-3.0）
- [SideStore](https://github.com/SideStore/SideStore) & [SideSign](https://github.com/SideStore/SideSign)（含 `cb93ka/SideSign` 内存权限保留思路）
- [StikDebug / StikJIT](https://github.com/StephenDev0/StikDebug) & [idevice](https://github.com/jkcoxson/idevice)

> **隐私与安全声明**：本仓库不包含任何个人 Apple ID 凭据、证书、配对文件或设备敏感信息。所有配对文件与证书均仅保存在用户设备本地沙盒中。本项目遵循上游 [**GNU Affero General Public License v3.0 (AGPL-3.0)**](./LICENSE) 开源协议。
