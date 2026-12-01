//
//  LCUltimateCore.swift
//  LiveContainerSwiftUI
//
//  Core infrastructure for LiveContainer 3.8.14 Ultimate:
//  - Edition feature flags (Performance / Ultimate / Ultimate-Debug)
//  - Pairing file management & structural validation (zero secret logging)
//  - Real host diagnostics & sanitized report exporter
//  - Safe pre-launch launcher resource cleanup (never alters game quality/FPS)
//  - Event-driven LocalDevVPN detection & instant resume coordinator (zero fixed waits)
//

import Foundation
import SwiftUI
import UIKit

enum LCEditionInfo {
#if LC_ENABLE_BUILTIN_STIKJIT
    static let hasBuiltInStikJIT = true
    static let stikJITVersion = "2.0.1"
#else
    static let hasBuiltInStikJIT = false
    static let stikJITVersion = "未包含 (Performance 版)"
#endif

#if LC_ULTIMATE_DEBUG
    static let isDebugEdition = true
    static let editionName = "3.8.14 Ultimate Debug"
#elseif LC_ENABLE_BUILTIN_STIKJIT
    static let isDebugEdition = false
    static let editionName = "3.8.14 Ultimate"
#else
    static let isDebugEdition = false
    static let editionName = "3.8.14 Performance"
#endif

    static var defaultJITEnabler: JITEnablerType {
#if LC_ENABLE_BUILTIN_STIKJIT
        if #available(iOS 17.4, *) {
            return .StikJITHeadless
        }
        return .StikJIT
#else
        return .StikJIT
#endif
    }

    static func ensureDefaultJITEnablerConfigured() {
        let defaults = LCUtils.appGroupUserDefault
        if defaults.object(forKey: "LCJITEnablerType") == nil {
            defaults.set(defaultJITEnabler.rawValue, forKey: "LCJITEnablerType")
        }
#if !LC_ENABLE_BUILTIN_STIKJIT
        if defaults.integer(forKey: "LCJITEnablerType") == JITEnablerType.StikJITHeadless.rawValue {
            defaults.set(JITEnablerType.StikJIT.rawValue, forKey: "LCJITEnablerType")
        }
#endif
    }
}

// MARK: - Pairing File Management (Local Only, Zero Credential Logging)

struct LCPairingFileStatus {
    let exists: Bool
    let isValidPlist: Bool
    let hasExpectedKeys: Bool
    let sourceLabel: String
    let activeURL: URL?
    let sideStorePairingExists: Bool

    var summaryText: String {
        guard exists else { return "未配置配对文件" }
        if !isValidPlist { return "文件已损毁（非有效 Plist）" }
        if !hasExpectedKeys { return "格式异常（缺少配对证书字段）" }
        return "有效（来源：\(sourceLabel)）"
    }
}

enum LCPairingFileManager {
    static var stikJITDir: URL {
        LCPath.docPath.appendingPathComponent("StikJIT", isDirectory: true)
    }

    static var stikJITPairingURL: URL {
        stikJITDir.appendingPathComponent("pairingFile.plist")
    }

    static var sideStorePairingURL: URL {
        LCPath.docPath.appendingPathComponent("SideStore/Documents/ALTPairingFile.mobiledevicepairing")
    }

    static var ddiCacheDir: URL {
        LCPath.docPath.appendingPathComponent("SideStore/Documents/DMG", isDirectory: true)
    }

    static func inspectStatus() -> LCPairingFileStatus {
        let fm = FileManager.default
        let ssExists = fm.fileExists(atPath: sideStorePairingURL.path)

        let candidate: (url: URL, label: String)?
        if fm.fileExists(atPath: stikJITPairingURL.path) {
            candidate = (stikJITPairingURL, "Documents/StikJIT/pairingFile.plist")
        } else if ssExists {
            candidate = (sideStorePairingURL, "内置 SideStore 配对文件")
        } else {
            candidate = nil
        }

        guard let active = candidate else {
            return LCPairingFileStatus(
                exists: false,
                isValidPlist: false,
                hasExpectedKeys: false,
                sourceLabel: "无",
                activeURL: nil,
                sideStorePairingExists: ssExists
            )
        }

        guard let data = try? Data(contentsOf: active.url), !data.isEmpty,
              let plistObj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = plistObj as? [String: Any] else {
            return LCPairingFileStatus(
                exists: true,
                isValidPlist: false,
                hasExpectedKeys: false,
                sourceLabel: active.label,
                activeURL: active.url,
                sideStorePairingExists: ssExists
            )
        }

        // Check structural keys without ever storing or logging their values
        let keys = Set(dict.keys)
        let hasCerts = keys.contains("HostCertificate") || keys.contains("DeviceCertificate") || keys.contains("RootCertificate")
        let hasIdentity = keys.contains("HostID") || keys.contains("UDID") || keys.contains("SystemBUID")
        return LCPairingFileStatus(
            exists: true,
            isValidPlist: true,
            hasExpectedKeys: hasCerts && hasIdentity,
            sourceLabel: active.label,
            activeURL: active.url,
            sideStorePairingExists: ssExists
        )
    }

    static func importPairingFile(from pickedURL: URL) throws {
        let accessed = pickedURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { pickedURL.stopAccessingSecurityScopedResource() }
        }
        let data = try Data(contentsOf: pickedURL)
        guard !data.isEmpty,
              let plistObj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = plistObj as? [String: Any],
              (dict["HostCertificate"] != nil || dict["DeviceCertificate"] != nil || dict["RootCertificate"] != nil) else {
            throw NSError(
                domain: "LCPairingFileManager",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "所选文件不是有效的 iOS 配对文件（.plist / .mobiledevicepairing）。"]
            )
        }
        try FileManager.default.createDirectory(at: stikJITDir, withIntermediateDirectories: true)
        try data.write(to: stikJITPairingURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        invalidateReadinessCache()
    }

    static func copyFromBuiltInSideStore() throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: sideStorePairingURL.path) else {
            throw NSError(
                domain: "LCPairingFileManager",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "未找到内置 SideStore 配对文件，请先在内置 SideStore 中导入配对文件或手动导入。"]
            )
        }
        let data = try Data(contentsOf: sideStorePairingURL)
        try fm.createDirectory(at: stikJITDir, withIntermediateDirectories: true)
        try data.write(to: stikJITPairingURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        invalidateReadinessCache()
    }

    static func removeStikJITPairingFile() throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: stikJITPairingURL.path) {
            try fm.removeItem(at: stikJITPairingURL)
        }
        invalidateReadinessCache()
    }

    static func invalidateReadinessCache() {
        LCUtils.appGroupUserDefault.removeObject(forKey: "LCUltimateLastJITDiagnostic")
    }
}

// MARK: - Safe Launcher Resource Optimizer (Never Alters Guest Quality / Resolution / FPS)

enum LCPerformanceOptimizer {
    private static let autoReleaseKey = "LCUltimateAutoReleaseBeforeLaunch"

    static var isAutoReleaseBeforeLaunchEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: autoReleaseKey) == nil {
                return true
            }
            return UserDefaults.standard.bool(forKey: autoReleaseKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: autoReleaseKey)
        }
    }

    /// Safely releases launcher-only in-memory caches immediately before handing off to a guest app.
    /// Does not modify guest game rendering, resolution, textures, FPS, or user-enabled tweaks.
    @discardableResult
    static func releaseLauncherResources(clearTemporaryFiles: Bool = false) -> (beforeBytes: UInt64, afterBytes: UInt64) {
        let before = currentFootprintBytes()

        // 1. Release shared in-memory URLCache responses (keeps persistent containers intact)
        URLCache.shared.memoryCapacity = 0
        URLCache.shared.removeAllCachedResponses()
        URLCache.shared.memoryCapacity = 4 * 1024 * 1024

        // 2. Release decoded UIImage icon bitmaps cached by launcher app list models
        // Hot pre-launch path only frees RAM bitmaps (zero disk I/O); manual cleanup also purges disk icon caches.
        let model = DataManager.shared.model
        for app in model.apps {
            if clearTemporaryFiles {
                app.appInfo.clearIconCache()
            } else {
                app.appInfo.cachedIcon = nil
                app.appInfo.cachedIconDark = nil
            }
        }
        for app in model.hiddenApps {
            if clearTemporaryFiles {
                app.appInfo.clearIconCache()
            } else {
                app.appInfo.cachedIcon = nil
                app.appInfo.cachedIconDark = nil
            }
        }

        // 3. Optionally clear orphaned files inside launcher tmp/ (never touches Documents/Applications/Data/Tweaks/SideStore/StikJIT)
        if clearTemporaryFiles {
            let fm = FileManager.default
            let tmpDir = fm.temporaryDirectory
            if let items = try? fm.contentsOfDirectory(at: tmpDir, includingPropertiesForKeys: nil) {
                for url in items {
                    // Preserve Inbox symlinks and active lock files
                    if url.lastPathComponent.hasSuffix("-Inbox") { continue }
                    try? fm.removeItem(at: url)
                }
            }
        }

        let after = currentFootprintBytes()
#if LC_ULTIMATE_DEBUG
        NSLog("[LCUltimate] releaseLauncherResources footprint: %llu -> %llu bytes", before, after)
#endif
        return (before, after)
    }

    static func prepareForGuestLaunchIfEnabled() {
        guard isAutoReleaseBeforeLaunchEnabled else { return }
        releaseLauncherResources(clearTemporaryFiles: false)
    }

    static func currentFootprintBytes() -> UInt64 {
        let dict = NSExtension.inspectHostEntitlementsAndMemory() as? [String: Any]
        return (dict?["footprintBytes"] as? NSNumber)?.uint64Value ?? 0
    }

    /// Normalizes a per-game JIT script setting into Base64 script data suitable for external
    /// StikDebug / StosDebug URL schemes, while letting Built-in StikJIT use native script paths.
    static func externalJITScriptData(from raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        if trimmed == "/Frameworks/StikJIT.framework/universal.js" || trimmed == "universal.js" || trimmed == "universal" {
            return LCUtils.base64EncodedUniversalJITScript()
        }
        if trimmed == "/Frameworks/StikJIT.framework/legacy.js" || trimmed == "legacy.js" || trimmed == "legacy" {
            if let legacyURL = Bundle.main.bundleURL
                .appendingPathComponent("Frameworks/StikJIT.framework/legacy.js") as URL?,
               let data = try? Data(contentsOf: legacyURL), !data.isEmpty {
                return data.base64EncodedString()
            }
            return nil
        }
        return trimmed
    }
}

// MARK: - Event-Driven LocalDevVPN Coordinator (Zero Fixed Delays)

@MainActor
final class LCLocalDevVPNCoordinator: ObservableObject {
    static let shared = LCLocalDevVPNCoordinator()

    @Published var pendingClassicMode: UInt?
    @Published var pendingResumeMessage: String?

    var isLocalDevVPNInstalled: Bool {
        guard let url = URL(string: "localdevvpn://") else { return false }
        return UIApplication.shared.canOpenURL(url)
    }

    var isStikDebugInstalled: Bool {
        let candidates = ["stikdebug://", "stikjit://"]
        return candidates.contains { s in
            guard let u = URL(string: s) else { return false }
            return UIApplication.shared.canOpenURL(u)
        }
    }

    func isLocalDevVPNTunnelActive() -> Bool {
        let info = NSExtension.inspectHostEntitlementsAndMemory() as? [String: Any]
        let vpn = info?["vpn"] as? [String: Any]
        return (vpn?["localDevVPNActive"] as? Bool) ?? false
    }

    /// Invokes LocalDevVPN's official URL scheme with callback back to LiveContainer.
    /// Does not add any fixed sleep; resumes immediately when iOS returns control to LiveContainer.
    func requestConnectLocalDevVPN(resumeClassicMode: UInt? = nil) -> Bool {
        let scheme = LCUtils.appUrlScheme() ?? "livecontainer"
        guard let url = URL(string: "localdevvpn://enable?scheme=\(scheme)") else {
            return false
        }
        guard UIApplication.shared.canOpenURL(url) else {
            return false
        }
        if let resumeClassicMode {
            pendingClassicMode = resumeClassicMode
            pendingResumeMessage = "等待 LocalDevVPN 连接完成后立即启动游戏..."
        }
        UIApplication.shared.open(url)
        return true
    }

    /// Called immediately on scene activation / callback URL; zero fixed delay.
    func resumePendingLaunchIfReady() {
        guard let classicMode = pendingClassicMode else { return }
        pendingClassicMode = nil
        pendingResumeMessage = nil
        LCPerformanceOptimizer.prepareForGuestLaunchIfEnabled()
        LCSharedUtils.launchToGuestApp(withClassicMode: classicMode)
    }
}

// MARK: - Real Host Diagnostics & Sanitized Report Builder

struct LCUltimateDiagnosticSnapshot {
    let editionName: String
    let appVersion: String
    let bundleID: String
    let iosVersion: String
    let physicalMemoryBytes: UInt64
    let footprintBytes: UInt64
    let peakFootprintBytes: UInt64
    let availableMemoryBytes: UInt64
    let estimatedJetsamLimitBytes: UInt64
    let thermalState: ProcessInfo.ThermalState

    // Layer 1: Binary/runtime code-signature entitlements via SecTask
    let signedGetTaskAllow: Bool
    let signedIncreasedMemory: Bool
    let signedExtendedVA: Bool
    let signedIncreasedDebugMemory: Bool

    // Layer 2: Provisioning profile (embedded.mobileprovision) actual portal authorizations
    let profileStatus: String
    let profileGetTaskAllow: Bool
    let profileIncreasedMemory: Bool
    let profileExtendedVA: Bool
    let profileIncreasedDebugMemory: Bool

    // Game Mode & ProMotion
    let lsSupportsGameMode: Bool
    let gcSupportsGameMode: Bool
    let appCategoryType: String
    let caDisableMinFrameDuration: Bool
    let maxScreenFPS: Int

    // JIT & Helper
    let currentJITEnabler: JITEnablerType
    let stikJITVersion: String
    let builtInStikJITCompiled: Bool
    let csDebugged: Bool
    let helperAvailable: Bool
    let helperBundleID: String
    let vpnTunnelActive: Bool
    let vpnAnyUtunActive: Bool
    let vpnInterfaceName: String
    let localDevVPNInstalled: Bool
    let stikDebugInstalled: Bool
    let pairingStatus: LCPairingFileStatus
    let ddiCachedFilesCount: Int
    let txmState: String
    let lastJITSuccess: Bool?
    let lastJITStage: String
    let lastJITError: String
    let lastJITDDIMounted: Bool?
    let lastJITTimestamp: Date?
    let lastJITLogs: [String]

    static func capture() -> LCUltimateDiagnosticSnapshot {
        let raw = (NSExtension.inspectHostEntitlementsAndMemory() as? [String: Any]) ?? [:]
        let signed = (raw["signedEntitlements"] as? [String: Any]) ?? [:]
        let profile = (raw["profileEntitlements"] as? [String: Any]) ?? [:]
        let info = (raw["infoPlist"] as? [String: Any]) ?? [:]
        let vpn = (raw["vpn"] as? [String: Any]) ?? [:]

        let defaults = LCUtils.appGroupUserDefault
        let rawEnabler = defaults.object(forKey: "LCJITEnablerType") != nil
            ? defaults.integer(forKey: "LCJITEnablerType")
            : LCEditionInfo.defaultJITEnabler.rawValue
        let enabler = JITEnablerType(rawValue: rawEnabler) ?? LCEditionInfo.defaultJITEnabler

        let lastDiag = (defaults.dictionary(forKey: "LCUltimateLastJITDiagnostic")) ?? [:]
        let lastSuccess: Bool? = (lastDiag["success"] as? NSNumber)?.boolValue
        let lastDDIMounted: Bool? = (lastDiag["ddiMounted"] as? NSNumber)?.boolValue
        let lastStage = (lastDiag["stage"] as? String) ?? "尚无记录"
        let lastError = (lastDiag["error"] as? String) ?? ""
        let txmState = (lastDiag["txmState"] as? String) ?? (LCUtils.isTXMScriptRequired() ? "present" : "unknown")
        let lastLogs = (lastDiag["logs"] as? [String]) ?? []
        let lastTS: Date?
        if let ts = (lastDiag["timestamp"] as? NSNumber)?.doubleValue, ts > 0 {
            lastTS = Date(timeIntervalSince1970: ts)
        } else {
            lastTS = nil
        }

        // Count cached DDI files in SideStore/Documents/DMG
        let ddiDir = LCPairingFileManager.ddiCacheDir
        let ddiFiles = (try? FileManager.default.contentsOfDirectory(atPath: ddiDir.path)) ?? []
        let ddiCount = ddiFiles.filter { !$0.hasPrefix(".") }.count

        let localDevInstalled = URL(string: "localdevvpn://").map { UIApplication.shared.canOpenURL($0) } ?? false
        let stikDebugInstalled = ["stikdebug://", "stikjit://"].contains { s in
            URL(string: s).map { UIApplication.shared.canOpenURL($0) } ?? false
        }

        let thermalRaw = (raw["thermalState"] as? Int) ?? ProcessInfo.processInfo.thermalState.rawValue
        let thermal = ProcessInfo.ThermalState(rawValue: thermalRaw) ?? .nominal

        return LCUltimateDiagnosticSnapshot(
            editionName: LCEditionInfo.editionName,
            appVersion: (info["CFBundleShortVersionString"] as? String) ?? "3.8.14",
            bundleID: (info["CFBundleIdentifier"] as? String) ?? "",
            iosVersion: "\(UIDevice.current.systemVersion) (\(UIDevice.current.buildVersion ?? "unknown"))",
            physicalMemoryBytes: (raw["physicalMemoryBytes"] as? NSNumber)?.uint64Value ?? ProcessInfo.processInfo.physicalMemory,
            footprintBytes: (raw["footprintBytes"] as? NSNumber)?.uint64Value ?? 0,
            peakFootprintBytes: (raw["peakFootprintBytes"] as? NSNumber)?.uint64Value ?? 0,
            availableMemoryBytes: (raw["availableMemoryBytes"] as? NSNumber)?.uint64Value ?? 0,
            estimatedJetsamLimitBytes: (raw["estimatedJetsamLimitBytes"] as? NSNumber)?.uint64Value ?? 0,
            thermalState: thermal,
            signedGetTaskAllow: (signed["getTaskAllow"] as? Bool) ?? false,
            signedIncreasedMemory: (signed["increasedMemoryLimit"] as? Bool) ?? false,
            signedExtendedVA: (signed["extendedVirtualAddressing"] as? Bool) ?? false,
            signedIncreasedDebugMemory: (signed["increasedDebuggingMemoryLimit"] as? Bool) ?? false,
            profileStatus: (profile["status"] as? String) ?? "unknown",
            profileGetTaskAllow: (profile["getTaskAllow"] as? Bool) ?? false,
            profileIncreasedMemory: (profile["increasedMemoryLimit"] as? Bool) ?? false,
            profileExtendedVA: (profile["extendedVirtualAddressing"] as? Bool) ?? false,
            profileIncreasedDebugMemory: (profile["increasedDebuggingMemoryLimit"] as? Bool) ?? false,
            lsSupportsGameMode: (info["LSSupportsGameMode"] as? Bool) ?? false,
            gcSupportsGameMode: (info["GCSupportsGameMode"] as? Bool) ?? false,
            appCategoryType: (info["LSApplicationCategoryType"] as? String) ?? "",
            caDisableMinFrameDuration: (info["CADisableMinimumFrameDurationOnPhone"] as? Bool) ?? false,
            maxScreenFPS: UIScreen.main.maximumFramesPerSecond,
            currentJITEnabler: enabler,
            stikJITVersion: (raw["stikJITVersion"] as? String) ?? LCEditionInfo.stikJITVersion,
            builtInStikJITCompiled: (raw["builtInStikJITCompiled"] as? Bool) ?? LCEditionInfo.hasBuiltInStikJIT,
            csDebugged: (raw["csDebugged"] as? Bool) ?? false,
            helperAvailable: (raw["helperAvailable"] as? Bool) ?? false,
            helperBundleID: (raw["helperBundleID"] as? String) ?? "",
            vpnTunnelActive: (vpn["localDevVPNActive"] as? Bool) ?? false,
            vpnAnyUtunActive: (vpn["anyUtunActive"] as? Bool) ?? false,
            vpnInterfaceName: (vpn["interfaceName"] as? String) ?? "",
            localDevVPNInstalled: localDevInstalled,
            stikDebugInstalled: stikDebugInstalled,
            pairingStatus: LCPairingFileManager.inspectStatus(),
            ddiCachedFilesCount: ddiCount,
            txmState: txmState,
            lastJITSuccess: lastSuccess,
            lastJITStage: lastStage,
            lastJITError: lastError,
            lastJITDDIMounted: lastDDIMounted,
            lastJITTimestamp: lastTS,
            lastJITLogs: lastLogs
        )
    }

    static func formatBytes(_ bytes: UInt64) -> String {
        if bytes == 0 { return "未知" }
        let gb = Double(bytes) / 1_073_741_824.0
        if gb >= 1.0 {
            return String(format: "%.2f GB", gb)
        }
        let mb = Double(bytes) / 1_048_576.0
        return String(format: "%.1f MB", mb)
    }

    var thermalLabel: String {
        switch thermalState {
        case .nominal: return "正常 (Nominal)"
        case .fair: return "轻度升温 (Fair)"
        case .serious: return "较热 (Serious)"
        case .critical: return "严重过热降频 (Critical)"
        @unknown default: return "未知"
        }
    }

    var txmLabel: String {
        switch txmState {
        case "present": return "Present (存在 TXM/SPTM，需脚本)"
        case "not_present": return "Not Present (无 TXM)"
        default: return "Unknown (未知，请执行检测)"
        }
    }

    func sanitizedReportText() -> String {
        // Redact Team ID suffix from bundle identifiers if present
        func redactBundleID(_ bid: String) -> String {
            let parts = bid.split(separator: ".")
            if parts.count >= 4 {
                return parts.prefix(3).joined(separator: ".") + ".[TEAM_REDACTED]"
            }
            return bid.isEmpty ? "unknown" : bid
        }

        let fmt = ISO8601DateFormatter()
        let ts = fmt.string(from: Date())
        let lastRunStr = lastJITTimestamp.map { fmt.string(from: $0) } ?? "none"
        let profileNote = profileStatus == "present" ? "已读取 embedded.mobileprovision" : "无法读取(\(profileStatus))"

        var lines: [String] = [
            "=== LiveContainer Ultimate 脱敏诊断报告 ===",
            "生成时间: \(ts)",
            "构建版本: \(editionName) (App \(appVersion))",
            "Bundle ID (脱敏): \(redactBundleID(bundleID))",
            "系统版本: iOS \(iosVersion)",
            "",
            "[内存与性能]",
            "设备物理内存: \(Self.formatBytes(physicalMemoryBytes))",
            "当前进程占用 (phys_footprint): \(Self.formatBytes(footprintBytes))",
            "当前进程峰值 (peak): \(Self.formatBytes(peakFootprintBytes))",
            "当前剩余可用内存 (os_proc_available_memory): \(Self.formatBytes(availableMemoryBytes))",
            "实测 Jetsam 可用总额估算: \(Self.formatBytes(estimatedJetsamLimitBytes))",
            "温控状态: \(thermalLabel)",
            "Game Mode (LS/GC/Category): \(lsSupportsGameMode) / \(gcSupportsGameMode) / \(appCategoryType)",
            "ProMotion (CADisableMinFrameDuration / Screen Max FPS): \(caDisableMinFrameDuration) / \(maxScreenFPS) Hz",
            "",
            "[权限三层核对 — 绝不将配置值等同于系统生效]",
            "描述文件状态: \(profileNote)",
            "get-task-allow: 签名=\(signedGetTaskAllow) | 描述文件=\(profileStatus == "present" ? String(profileGetTaskAllow) : "未知")",
            "increased-memory-limit: 签名=\(signedIncreasedMemory) | 描述文件=\(profileStatus == "present" ? String(profileIncreasedMemory) : "未知")",
            "extended-virtual-addressing: 签名=\(signedExtendedVA) | 描述文件=\(profileStatus == "present" ? String(profileExtendedVA) : "未知")",
            "increased-debugging-memory-limit: 签名=\(signedIncreasedDebugMemory) | 描述文件=\(profileStatus == "present" ? String(profileIncreasedDebugMemory) : "未知")",
            "",
            "[JIT 与辅助进程]",
            "当前 JIT 引擎: \(currentJITEnabler.displayName)",
            "内置 StikJIT 支持: \(builtInStikJITCompiled) (版本: \(stikJITVersion))",
            "当前进程 CS_DEBUGGED: \(csDebugged)",
            "TXM/SPTM: \(txmLabel)",
            "LocalDevVPN 隧道 (10.7.0.x): \(vpnTunnelActive ? "已连接(\(vpnInterfaceName))" : "未检测到") | App已安装=\(localDevVPNInstalled)",
            "外置 StikDebug 已安装: \(stikDebugInstalled)",
            "配对文件状态: \(pairingStatus.summaryText) (内容已脱敏，未导出)",
            "DDI 本地缓存文件数: \(ddiCachedFilesCount) | 最近挂载状态: \(lastJITDDIMounted.map { $0 ? "已挂载" : "未挂载/未知" } ?? "未知")",
            "辅助进程 LiveProcess: \(helperAvailable ? "可用" : "缺失")",
            "最近一次 JIT 检查/启动时间: \(lastRunStr)",
            "最近一次结果: \(lastJITSuccess.map { $0 ? "成功" : "失败" } ?? "尚无记录") | 阶段: \(lastJITStage)",
        ]
        if !lastJITError.isEmpty {
            lines.append("最近一次错误: \(lastJITError)")
        }
        if !lastJITLogs.isEmpty {
            lines.append("")
            lines.append("[最近一次脱敏阶段日志]")
            lines.append(contentsOf: lastJITLogs)
        }
        return lines.joined(separator: "\n")
    }
}
