# LiveContainer 3.8.14 Ultimate（三合一性能增强版）

基于官方 **LiveContainer 3.8.14 (`f7965ef`)** 与内置 **SideStore `0.7.0+044bd72a`**（`SideSign@752d1ef6`），源码级整合：
- **主程序与 LiveProcess 系统游戏模式**（`LSSupportsGameMode` / `GCSupportsGameMode` / `public.app-category.games`，保留原始 Bundle ID `com.kdt.livecontainer` 与 ProMotion 支持）
- **三项内存权限保留与免费账号回退机制**（源码级移植 `cb93ka/SideSign@31fc678b` 至 `SideSign@752d1ef6`，并在 `FetchProvisioningProfilesOperation.swift` 中增加两级免费账号优雅回退与已授权能力保留，绝不伪造未授权权限）
- **内置 StikJIT 2.0.1 引擎（零额外 App ID）**（基于官方历史 `stikjit-poc` 架构并升级至 `StikJIT.xcframework 2.0.1`，复用现有 `LiveProcess.appex`，纯事件回调驱动无固定等待）
- **LocalDevVPN 自动检测与一键唤起恢复**、**本地配对文件管理与内置 SideStore 复用**、**DDI 检查/准备/缓存重置**、**单游戏独立 JIT 脚本编辑器**
- **「性能与 JIT 中心」诊断与安全资源释放面板**

## 三版本产物
1. `LiveContainer-SideStore-3.8.14-Performance.ipa`（不含内置 StikJIT 的备用性能版）
2. `LiveContainer-SideStore-3.8.14-Ultimate.ipa`（默认主力三合一增强版）
3. `LiveContainer-SideStore-3.8.14-Ultimate-Debug.ipa`（含详细脱敏调试日志的排错版）

> **隐私与安全声明**：本仓库不包含任何个人 Apple ID 凭据、证书、配对文件或设备敏感信息。
