//
//  LCPerformanceJITCenterView.swift
//  LiveContainerSwiftUI
//
//  「性能与 JIT 中心」Diagnostics, Pairing/DDI Manager, Per-Game JIT Script Editor,
//  and Safe Resource Optimization Controls for LiveContainer 3.8.14 Ultimate.
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct LCPerformanceJITCenterView: View {
    @EnvironmentObject private var sharedModel: SharedModel

    @State private var snapshot = LCUltimateDiagnosticSnapshot.capture()
    @State private var isBusy = false
    @State private var busyStatus = ""
    @State private var alertTitle = ""
    @State private var alertMessage = ""
    @State private var showAlert = false

    @State private var showPairingImporter = false
    @State private var showReportSheet = false
    @State private var reportText = ""

    @AppStorage("LCJITEnablerType", store: LCUtils.appGroupUserDefault) var jitEnabler: JITEnablerType = LCEditionInfo.defaultJITEnabler
    @AppStorage("LCStikJITForceScript", store: LCUtils.appGroupUserDefault) var globalForceScript = false
    @AppStorage("LCSwitchAppWithoutAsking") var silentSwitchApp = false
    @State private var autoReleaseBeforeLaunch = LCPerformanceOptimizer.isAutoReleaseBeforeLaunchEnabled

    var body: some View {
        Form {
            // MARK: Edition Summary
            Section {
                row("构建版本", snapshot.editionName)
                row("LiveContainer 基础版本", snapshot.appVersion)
                row("系统版本", "iOS \(snapshot.iosVersion)")
                row("Bundle ID", snapshot.bundleID.isEmpty ? "未知" : snapshot.bundleID)
            } header: {
                Text("环境概览")
            }

            // MARK: Performance & Memory Diagnostics
            Section {
                row("设备物理内存", LCUltimateDiagnosticSnapshot.formatBytes(snapshot.physicalMemoryBytes))
                row("当前进程占用", LCUltimateDiagnosticSnapshot.formatBytes(snapshot.footprintBytes))
                row("当前进程峰值", LCUltimateDiagnosticSnapshot.formatBytes(snapshot.peakFootprintBytes))
                row("当前剩余可用内存", LCUltimateDiagnosticSnapshot.formatBytes(snapshot.availableMemoryBytes))
                row("实测 Jetsam 总额估算", LCUltimateDiagnosticSnapshot.formatBytes(snapshot.estimatedJetsamLimitBytes))
                row("设备温控状态", snapshot.thermalLabel)
                row("系统游戏模式配置", gameModeSummary)
                row("ProMotion 高刷配置", proMotionSummary)
            } header: {
                Text("性能与内存诊断")
            } footer: {
                Text("内存数值来自 Darwin task_vm_info 与 os_proc_available_memory 实测，不虚报扩容上限。高刷新率仅允许支持高刷的游戏按需使用，不强制锁 120 FPS。")
            }

            // MARK: 3-Layer Memory Entitlement Audit
            Section {
                entitlementRow(
                    title: "Increased Memory Limit",
                    key: "increased-memory-limit",
                    signed: snapshot.signedIncreasedMemory,
                    profile: snapshot.profileStatus == "present" ? snapshot.profileIncreasedMemory : nil
                )
                entitlementRow(
                    title: "Extended Virtual Addressing",
                    key: "extended-virtual-addressing",
                    signed: snapshot.signedExtendedVA,
                    profile: snapshot.profileStatus == "present" ? snapshot.profileExtendedVA : nil
                )
                entitlementRow(
                    title: "Increased Debugging Memory Limit",
                    key: "increased-debugging-memory-limit",
                    signed: snapshot.signedIncreasedDebugMemory,
                    profile: snapshot.profileStatus == "present" ? snapshot.profileIncreasedDebugMemory : nil
                )
                entitlementRow(
                    title: "Get-Task-Allow (JIT 必需)",
                    key: "get-task-allow",
                    signed: snapshot.signedGetTaskAllow,
                    profile: snapshot.profileStatus == "present" ? snapshot.profileGetTaskAllow : nil
                )
            } header: {
                Text("三项内存权限与签名核对")
            } footer: {
                Text("严格区分「当前二进制签名权限 (SecTask)」与「描述文件 embedded.mobileprovision 实际授权」。其中 Extended Virtual Addressing 与 Increased Debugging Memory Limit 受苹果开发者门户政策限制，免费个人账号通常无法由苹果签发（SideStore 已启用请求并在被拒时自动回退以保证可安装；若改用 $99/年付费开发者账号重签将自动保留全部已授权项，免费账号下可正常运行 Increased Memory Limit + Get-Task-Allow）。")
            }

            // MARK: JIT Diagnostics
            Section {
                row("当前 JIT 引擎", jitEnabler.displayName)
                row("StikJIT 版本", snapshot.stikJITVersion)
                row("当前进程 CS_DEBUGGED", snapshot.csDebugged ? "已激活" : "未激活（启动 JIT 游戏时按需激活）")
                row("TXM / SPTM 状态", snapshot.txmLabel)
                row("LocalDevVPN 状态", vpnSummary)
                row("配对文件状态", snapshot.pairingStatus.summaryText)
                row("DDI 状态", ddiSummary)
                row("辅助进程 (LiveProcess)", snapshot.helperAvailable ? "可用（无需额外 App ID）" : "缺失（请保留扩展重新安装）")
                row("最近一次 JIT 结果", lastResultSummary)
                if !snapshot.lastJITError.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("最近一次错误")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Text(snapshot.lastJITError)
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                }
            } header: {
                Text("JIT 诊断")
            }

            // MARK: Quick Actions
            Section {
                if isBusy {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(busyStatus)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                }

                if UserDefaults.stikDebugExist() {
                    Button("打开内置 StikDebug 3.2.2（多任务浮窗）") {
                        LCUtils.openStikDebug(multitask: true)
                    }
                    Button("打开内置 StikDebug 3.2.2（单任务独占）") {
                        LCUtils.openStikDebug(multitask: false)
                    }
                }

                if LCEditionInfo.hasBuiltInStikJIT {
                    Button("测试内置 JIT / 检查并准备 DDI") {
                        runHelperUtility(operation: "prepareDevice", label: "正在通过 LiveProcess 检测 VPN / 配对 / DDI 与 TXM...")
                    }
                    .disabled(isBusy)

                    Button("检查 DDI 挂载状态") {
                        runHelperUtility(operation: "checkDDI", label: "正在查询设备 DDI 挂载状态...")
                    }
                    .disabled(isBusy)

                    Button("重置 DDI 缓存", role: .destructive) {
                        runHelperUtility(operation: "resetDDI", label: "正在清除本地 DDI 缓存文件...")
                    }
                    .disabled(isBusy)
                }

                if snapshot.localDevVPNInstalled {
                    Button(snapshot.vpnTunnelActive ? "重新触发 LocalDevVPN 连接" : "连接 LocalDevVPN") {
                        _ = LCLocalDevVPNCoordinator.shared.requestConnectLocalDevVPN(resumeClassicMode: nil)
                    }
                }

                Button("刷新并检查内存权限") {
                    snapshot = LCUltimateDiagnosticSnapshot.capture()
                    presentInfo(
                        title: "权限与内存核对完成",
                        message: "物理内存：\(LCUltimateDiagnosticSnapshot.formatBytes(snapshot.physicalMemoryBytes))\n"
                            + "当前占用：\(LCUltimateDiagnosticSnapshot.formatBytes(snapshot.footprintBytes))\n"
                            + "剩余可用：\(LCUltimateDiagnosticSnapshot.formatBytes(snapshot.availableMemoryBytes))\n"
                            + "Increased Memory Limit：签名=\(snapshot.signedIncreasedMemory ? "有" : "无") / 描述文件=\(profileBoolText(snapshot.profileIncreasedMemory))\n"
                            + "Extended Virtual Addressing：签名=\(snapshot.signedExtendedVA ? "有" : "无") / 描述文件=\(profileBoolText(snapshot.profileExtendedVA))\n"
                            + "Increased Debugging Memory：签名=\(snapshot.signedIncreasedDebugMemory ? "有" : "无") / 描述文件=\(profileBoolText(snapshot.profileIncreasedDebugMemory))"
                    )
                }

                // Pairing file actions
                NavigationLink {
                    LCOnDevicePairingView()
                } label: {
                    Label("iOS 27 本机无线自配对（免电脑）", systemImage: "iphone.radiowaves.left.and.right")
                        .font(.headline)
                }

                Button("导入 / 更换配对文件 (.plist / .mobiledevicepairing)") {
                    showPairingImporter = true
                }
                if snapshot.pairingStatus.sideStorePairingExists {
                    Button("一键复用内置 SideStore 配对文件") {
                        do {
                            let kind = try LCPairingFileManager.copyFromBuiltInSideStore()
                            snapshot = LCUltimateDiagnosticSnapshot.capture()
                            presentInfo(title: "复用成功", message: "已从内置 SideStore 复制配对文件（格式：\(kind.rawValue)）至 Documents/StikJIT/pairingFile.plist。")
                        } catch {
                            presentInfo(title: "操作失败", message: error.localizedDescription)
                        }
                    }
                }
                if FileManager.default.fileExists(atPath: LCPairingFileManager.stikJITPairingURL.path) {
                    if #available(iOS 16.0, *) {
                        ShareLink(item: LCPairingFileManager.stikJITPairingURL) {
                            Label("导出 / 分享当前配对文件（可导入 LocalDevVPN）", systemImage: "square.and.arrow.up")
                        }
                    }
                    Button("删除已导入的 StikJIT 配对文件", role: .destructive) {
                        do {
                            try LCPairingFileManager.removeStikJITPairingFile()
                            snapshot = LCUltimateDiagnosticSnapshot.capture()
                            presentInfo(title: "已删除", message: "已移除 Documents/StikJIT/pairingFile.plist 并重置就绪状态。")
                        } catch {
                            presentInfo(title: "删除失败", message: error.localizedDescription)
                        }
                    }
                }

                NavigationLink {
                    LCJITScriptsManagerView()
                } label: {
                    Text("管理各游戏 JIT 脚本")
                }

                Button("清理可安全释放的启动器缓存") {
                    let result = LCPerformanceOptimizer.releaseLauncherResources(clearTemporaryFiles: true)
                    snapshot = LCUltimateDiagnosticSnapshot.capture()
                    presentInfo(
                        title: "缓存已清理",
                        message: "清理前内存占用：\(LCUltimateDiagnosticSnapshot.formatBytes(result.beforeBytes))\n清理后内存占用：\(LCUltimateDiagnosticSnapshot.formatBytes(result.afterBytes))\n（仅清理启动器图片/网络缓存与临时文件，不触碰游戏存档与模组。）"
                    )
                }

                Picker("切换 JIT 引擎", selection: $jitEnabler) {
                    ForEach(JITEnablerType.availableCases) { engine in
                        Text(engine.displayName).tag(engine)
                    }
                }

                if LCEditionInfo.hasBuiltInStikJIT {
                    Toggle("全局强制执行 JIT 脚本 (Force Script)", isOn: $globalForceScript)
                }

                Button("导出脱敏诊断日志") {
                    reportText = snapshot.sanitizedReportText()
                    showReportSheet = true
                }
            } header: {
                Text("诊断与管理操作")
            }

            // MARK: Safe Performance & Single-Task Switching
            Section {
                Toggle("游戏启动前自动释放启动器缓存", isOn: $autoReleaseBeforeLaunch)
                    .onChange(of: autoReleaseBeforeLaunch) { newVal in
                        LCPerformanceOptimizer.isAutoReleaseBeforeLaunchEnabled = newVal
                    }

                Toggle("单任务快速切换游戏（不弹窗确认）", isOn: $silentSwitchApp)
            } header: {
                Text("安全性能与单任务切换")
            } footer: {
                Text("开启「单任务快速切换游戏」后，通过快捷方式从游戏 A 切往游戏 B 将直接结束旧游戏并启动新游戏。风险提示：若旧游戏尚未完成存档写入，直接切换可能导致未保存进度丢失，请按需开启。")
            }
        }
        .navigationTitle("性能与 JIT 中心")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            snapshot = LCUltimateDiagnosticSnapshot.capture()
        }
        .fileImporter(
            isPresented: $showPairingImporter,
            allowedContentTypes: [.propertyList, .xml, .data],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                do {
                    let kind = try LCPairingFileManager.importPairingFile(from: url)
                    snapshot = LCUltimateDiagnosticSnapshot.capture()
                    let extraHint = kind == .lockdown
                        ? "\n\n注意：该文件为旧版 Lockdown 格式，StikJIT 2.0.1 需要 RemotePairing 格式，建议在上方使用「iOS 27 本机无线自配对」重新生成。"
                        : ""
                    presentInfo(title: "配对文件导入成功", message: "识别格式：\(kind.rawValue)\n已保存至本地 Documents/StikJIT/pairingFile.plist（绝不上传或记录密钥）。\(extraHint)")
                } catch {
                    presentInfo(title: "配对文件无效", message: error.localizedDescription)
                }
            case .failure(let error):
                presentInfo(title: "导入失败", message: error.localizedDescription)
            }
        }
        .alert(alertTitle, isPresented: $showAlert) {
            Button("确定", role: .cancel) {}
        } message: {
            Text(alertMessage)
        }
        .sheet(isPresented: $showReportSheet) {
            LCSanitizedReportSheet(reportText: reportText)
        }
    }

    private var gameModeSummary: String {
        let ok = snapshot.lsSupportsGameMode && snapshot.gcSupportsGameMode && snapshot.appCategoryType == "public.app-category.games"
        return ok
            ? "已配置 (LS+GC=true, games)"
            : "部分缺失 (LS=\(snapshot.lsSupportsGameMode), GC=\(snapshot.gcSupportsGameMode), cat=\(snapshot.appCategoryType))"
    }

    private var proMotionSummary: String {
        "\(snapshot.caDisableMinFrameDuration ? "已启用" : "未配置") · 屏幕上限 \(snapshot.maxScreenFPS) Hz"
    }

    private var vpnSummary: String {
        if snapshot.vpnTunnelActive {
            return "已连接 (\(snapshot.vpnInterfaceName), 10.7.0.1 环回实测通过)"
        }
        if snapshot.localDevVPNInstalled {
            return snapshot.vpnAnyUtunActive ? "环回未通（检测到其他 utun，请开启 LocalDevVPN）" : "未连接（已安装 LocalDevVPN）"
        }
        return "未检测到隧道（未安装 LocalDevVPN）"
    }

    private var ddiSummary: String {
        let mountPart: String
        if let mounted = snapshot.lastJITDDIMounted {
            mountPart = mounted ? "已挂载" : "未挂载"
        } else {
            mountPart = "未检测"
        }
        return "\(mountPart) · 本地缓存 \(snapshot.ddiCachedFilesCount) 个文件"
    }

    private var lastResultSummary: String {
        guard let ok = snapshot.lastJITSuccess else {
            return "尚无记录"
        }
        return ok ? "成功 (\(snapshot.lastJITStage))" : "失败 (\(snapshot.lastJITStage))"
    }

    private func profileBoolText(_ val: Bool) -> String {
        snapshot.profileStatus == "present" ? (val ? "已授权" : "未授权") : "未知"
    }

    @ViewBuilder
    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.trailing)
        }
    }

    @ViewBuilder
    private func entitlementRow(title: String, key: String, signed: Bool, profile: Bool?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.subheadline)
            Text("com.apple.developer.kernel.\(key)".replacingOccurrences(of: "com.apple.developer.kernel.get-task-allow", with: "get-task-allow"))
                .font(.caption2)
                .foregroundColor(.secondary)
            HStack(spacing: 12) {
                Label("签名：\(signed ? "已包含" : "无")", systemImage: signed ? "checkmark.circle.fill" : "minus.circle")
                    .font(.caption)
                    .foregroundColor(signed ? .green : .secondary)
                if let profile {
                    Label("描述文件：\(profile ? "已授权" : "未授权")", systemImage: profile ? "checkmark.shield.fill" : "xmark.shield")
                        .font(.caption)
                        .foregroundColor(profile ? .green : .orange)
                } else {
                    Label("描述文件：未知", systemImage: "questionmark.circle")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func presentInfo(title: String, message: String) {
        alertTitle = title
        alertMessage = message
        showAlert = true
    }

    private func runHelperUtility(operation: String, label: String) {
        isBusy = true
        busyStatus = label
        let docPath = LCPath.docPath.path
        DispatchQueue.global(qos: .userInitiated).async {
            let result = (NSExtension.runStikJITUtilityOperation(operation, docPath: docPath, timeout: 5.0) as? [String: Any]) ?? [:]
            DispatchQueue.main.async {
                self.isBusy = false
                self.busyStatus = ""
                self.snapshot = LCUltimateDiagnosticSnapshot.capture()

                let ok = (result["success"] as? Bool) ?? false
                let readiness = (result["readiness"] as? String) ?? ""
                let reason = (result["reason"] as? String) ?? (result["error"] as? String) ?? ""
                let txm = (result["txmState"] as? String) ?? "unknown"
                let mounted = (result["ddiMounted"] as? Bool) ?? false

                if operation == "prepareDevice" {
                    if readiness == "ready" || ok {
                        self.presentInfo(
                            title: "内置 StikJIT 环境就绪",
                            message: "LocalDevVPN 连通正常，DDI 已挂载。\nTXM/SPTM 状态：\(txm)\nStikJIT 版本：\(LCEditionInfo.stikJITVersion)"
                        )
                    } else if readiness == "unreachable" {
                        self.presentInfo(
                            title: "设备暂不可达 (Unreachable)",
                            message: "未能连接到 10.7.0.1 RSD 隧道：\n\(reason)\n\n请确认已打开 LocalDevVPN 并开启开发者模式。"
                        )
                    } else {
                        self.presentInfo(
                            title: "准备未完成",
                            message: reason.isEmpty ? "未知错误" : reason
                        )
                    }
                } else if operation == "checkDDI" {
                    if ok {
                        self.presentInfo(
                            title: "DDI 状态检测结果",
                            message: "DDI 挂载状态：\(mounted ? "已挂载" : "未挂载")\nTXM/SPTM：\(txm)"
                        )
                    } else {
                        self.presentInfo(title: "DDI 检测失败", message: reason.isEmpty ? "无法连接设备或配对文件不可用" : reason)
                    }
                } else if operation == "resetDDI" {
                    if ok {
                        self.presentInfo(title: "DDI 缓存已重置", message: "已清除本地缓存文件，下次准备或启动 JIT 游戏时将自动按当前系统版本重新下载。")
                    } else {
                        self.presentInfo(title: "重置失败", message: reason)
                    }
                }
            }
        }
    }
}

// MARK: - Per-Game JIT Script Manager & In-App Editor

struct LCJITScriptsManagerView: View {
    @EnvironmentObject private var sharedModel: SharedModel
    @State private var editingApp: LCAppModel?

    var body: some View {
        List {
            Section {
                Text("可为每款游戏单独选择 universal.js（推荐，兼容 iOS 26/27 TXM）、legacy.js，或导入/在线编辑自定义脚本。不强制所有游戏共用同一脚本。")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Section("已安装应用与游戏") {
                ForEach(sharedModel.apps, id: \.self) { app in
                    Button {
                        editingApp = app
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(app.appInfo.displayName())
                                    .foregroundColor(.primary)
                                Text(scriptSummary(for: app))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            if app.uiIsJITNeeded {
                                Text("JIT")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.accentColor.opacity(0.18))
                                    .cornerRadius(4)
                            }
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("各游戏 JIT 脚本管理")
        .sheet(item: $editingApp) { app in
            LCAppJITScriptEditorSheet(model: app)
        }
    }

    private func scriptSummary(for app: LCAppModel) -> String {
        guard let raw = app.jitLaunchScriptJs, !raw.isEmpty else {
            return "无脚本 (推荐·仅激活 JIT，或按 StikDebug 自动匹配)"
        }
        if raw == "auto" {
            return "自动匹配 (按 StikDebug 规则)"
        }
        if raw == "/Frameworks/StikJIT.framework/universal.js" {
            return "内置：universal.js"
        }
        if raw == "/Frameworks/StikJIT.framework/legacy.js" {
            return "内置：legacy.js"
        }
        if raw == "/Geode.js" {
            return "内置：Geode.js"
        }
        if raw == "/maciOS.js" {
            return "内置：maciOS.js"
        }
        return "自定义脚本（Base64，\(raw.count) 字符）"
    }
}

struct LCAppJITScriptEditorSheet: View {
    @ObservedObject var model: LCAppModel
    @Environment(\.dismiss) private var dismiss

    @State private var mode: ScriptMode = .none
    @State private var customSource: String = ""
    @State private var showFileImporter = false
    @State private var errorMsg = ""
    @State private var showError = false

    enum ScriptMode: String, CaseIterable, Identifiable {
        case none = "无脚本 (推荐·普通游戏仅激活 JIT)"
        case auto = "自动匹配 (StikDebug 自动脚本表)"
        case universal = "universal.js (MeloNX/LiveExec32 等)"
        case geode = "Geode.js (几何冲刺 Geode)"
        case legacy = "legacy.js (DolphiniOS/UTM/Flycast)"
        case macios = "maciOS.js (maciOS)"
        case custom = "自定义脚本 (.js)"
        var id: String { rawValue }
    }

    var body: some View {
        NavigationView {
            Form {
                Section("基本开关") {
                    Toggle("启动时启用 JIT (isJITNeeded)", isOn: $model.uiIsJITNeeded)
                    Picker("脚本模式", selection: $mode) {
                        ForEach(ScriptMode.allCases) { m in
                            Text(m.rawValue).tag(m)
                        }
                    }
                }

                if mode == .custom {
                    Section {
                        Button("从文件导入 .js 脚本") {
                            showFileImporter = true
                        }
                        TextEditor(text: $customSource)
                            .font(.system(.caption, design: .monospaced))
                            .frame(minHeight: 220)
                    } header: {
                        Text("自定义脚本内容（保存时自动 Base64 编码）")
                    }
                }

                Section {
                    Button("恢复默认（无脚本·仅激活 JIT）", role: .destructive) {
                        mode = .none
                        customSource = ""
                        model.jitLaunchScriptJs = nil
                    }
                }
            }
            .navigationTitle(model.appInfo.displayName())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { saveAndClose() }
                }
            }
            .onAppear { loadCurrent() }
            .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.javaScript, .plainText], allowsMultipleSelection: false) { res in
                switch res {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    do {
                        customSource = try String(contentsOf: url, encoding: .utf8)
                    } catch {
                        errorMsg = "读取脚本失败：\(error.localizedDescription)"
                        showError = true
                    }
                case .failure(let err):
                    errorMsg = err.localizedDescription
                    showError = true
                }
            }
            .alert("脚本错误", isPresented: $showError) {
                Button("确定", role: .cancel) {}
            } message: {
                Text(errorMsg)
            }
        }
    }

    private func loadCurrent() {
        let raw = model.jitLaunchScriptJs ?? ""
        if raw.isEmpty {
            mode = .none
        } else if raw == "auto" {
            mode = .auto
        } else if raw == "/Frameworks/StikJIT.framework/universal.js" {
            mode = .universal
        } else if raw == "/Frameworks/StikJIT.framework/legacy.js" {
            mode = .legacy
        } else if raw == "/Geode.js" {
            mode = .geode
        } else if raw == "/maciOS.js" {
            mode = .macios
        } else {
            mode = .custom
            if let data = Data(base64Encoded: raw), let decoded = String(data: data, encoding: .utf8) {
                customSource = decoded
            } else {
                customSource = raw
            }
        }
    }

    private func saveAndClose() {
        switch mode {
        case .none:
            model.jitLaunchScriptJs = nil
        case .auto:
            model.jitLaunchScriptJs = "auto"
        case .universal:
            model.jitLaunchScriptJs = "/Frameworks/StikJIT.framework/universal.js"
        case .geode:
            model.jitLaunchScriptJs = "/Geode.js"
        case .legacy:
            model.jitLaunchScriptJs = "/Frameworks/StikJIT.framework/legacy.js"
        case .macios:
            model.jitLaunchScriptJs = "/maciOS.js"
        case .custom:
            let trimmed = customSource.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                errorMsg = "自定义脚本内容不能为空，请导入或输入脚本，或切换为无脚本。"
                showError = true
                return
            }
            model.jitLaunchScriptJs = Data(trimmed.utf8).base64EncodedString()
        }
        dismiss()
    }
}

// MARK: - iOS 27 On-Device Wireless Self-Pairing View

struct LCOnDevicePairingView: View {
    @ObservedObject private var controller = LCOnDevicePairingController.shared
    @State private var currentStatus = LCPairingFileManager.inspectStatus()

    var body: some View {
        Form {
            Section {
                HStack {
                    Text("当前配对状态")
                    Spacer()
                    Text(currentStatus.summaryText)
                        .font(.caption)
                        .foregroundColor(currentStatus.isReadyForBuiltInStikJIT ? .green : .orange)
                        .multilineTextAlignment(.trailing)
                }
                HStack {
                    Text("系统版本")
                    Spacer()
                    Text("iOS \(UIDevice.current.systemVersion)")
                        .foregroundColor(.secondary)
                }
            } header: {
                Text("当前状态")
            } footer: {
                Text("基于 iOS 27 原生无线开发者配对协议（_remotepairing-pairable-host._tcp），无需连接电脑，直接在本机生成 RemotePairing 配对文件供内置 StikJIT 2.0.1 与内置 SideStore 使用。")
            }

            Section {
                phaseCard
            } header: {
                Text("配对进度与操作")
            }

            Section {
                Toggle("配对完成后自动同步到内置 SideStore", isOn: $controller.syncToBuiltInSideStore)
                    .disabled(controller.isRunning)
                Toggle("后台静音保活（推荐开启，切往设置不断连）", isOn: $controller.keepAliveAudio)
                    .disabled(controller.isRunning)
                Toggle("后台定位保活（可选备用）", isOn: $controller.keepAliveLocation)
                    .disabled(controller.isRunning)
            } header: {
                Text("保活与同步选项")
            } footer: {
                Text("iOS 27 会同时启动灵动岛 / 后台继续任务，并在连接后通过系统通知推送 6 位验证码；开启后台静音保活可进一步防止切去系统设置时被挂起。")
            }

            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("1. 确保 iPhone 已连接 Wi-Fi，且系统「设置 -> 隐私与安全性 -> 开发者模式」已开启。")
                    Text("2. 点击上方「开始本机无线自配对」，允许「本地网络」与「通知」权限。")
                    Text("3. 切到系统「设置 -> 隐私与安全性 -> 开发者模式」，拉到底部点击「与 LiveContainer 配对 / Pair with LiveContainer」。")
                    Text("4. 顶部通知或灵动岛会立即弹出 6 位配对码，在系统设置中输入该配对码。")
                    Text("5. 收到「本机自配对完成」通知后返回本页，文件已自动写入内置 StikJIT；如需导入 LocalDevVPN，点击「导出 / 分享配对文件」即可。")
                }
                .font(.caption)
                .foregroundColor(.secondary)
                .padding(.vertical, 4)
            } header: {
                Text("iOS 27 手机端自配对步骤")
            }
        }
        .navigationTitle("iOS 27 本机自配对")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            currentStatus = LCPairingFileManager.inspectStatus()
        }
        .onChange(of: controller.phase) { _ in
            currentStatus = LCPairingFileManager.inspectStatus()
        }
    }

    @ViewBuilder
    private var phaseCard: some View {
        switch controller.phase {
        case .idle:
            Button {
                controller.start()
            } label: {
                HStack {
                    Spacer()
                    Label("开始本机无线自配对", systemImage: "play.circle.fill")
                        .font(.headline)
                    Spacer()
                }
                .padding(.vertical, 6)
            }

        case .requestingPermission:
            HStack(spacing: 12) {
                ProgressView()
                Text("正在请求本地网络与通知权限，请在系统弹窗中点击允许...")
                    .font(.subheadline)
            }
            Button("取消配对", role: .destructive) {
                controller.cancel()
            }

        case .waitingForDevice(let port):
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("正在本机广播无线配对服务...")
                        .font(.headline)
                }
                Text(port > 0
                    ? "监听端口：\(port)（已发布 _remotepairing-pairable-host._tcp）\n请现在前往系统「设置 -> 隐私与安全性 -> 开发者模式」点击「与 LiveContainer 配对」。"
                    : "正在初始化本机监听端口，请稍候...")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.vertical, 4)

            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                Label("前往系统设置", systemImage: "gear")
            }

            Button("取消配对", role: .destructive) {
                controller.cancel()
            }

        case .showPin(let pin):
            VStack(alignment: .center, spacing: 8) {
                Text("请在系统设置输入此 6 位配对码")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                Text(pin)
                    .font(.system(size: 38, weight: .bold, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity)
                Text("验证码已同步发送至顶部系统通知与灵动岛，可直接切回系统设置输入。")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.vertical, 8)

            Button("取消配对", role: .destructive) {
                controller.cancel()
            }

        case .success(let info):
            VStack(alignment: .leading, spacing: 6) {
                Label("本机无线自配对成功！", systemImage: "checkmark.seal.fill")
                    .font(.headline)
                    .foregroundColor(.green)
                Text("设备：\(info.deviceName) (\(info.deviceModel))")
                    .font(.subheadline)
                Text(info.syncedSideStore
                    ? "已自动保存为 RemotePairing 文件至内置 StikJIT，并同步至内置 SideStore。"
                    : "已自动保存为 RemotePairing 文件至内置 StikJIT。")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.vertical, 4)

            if #available(iOS 16.0, *) {
                ShareLink(item: LCPairingFileManager.stikJITPairingURL) {
                    Label("导出 / 分享配对文件（可导入 LocalDevVPN）", systemImage: "square.and.arrow.up")
                }
            }

            Button("重新发起自配对") {
                controller.reset()
                controller.start()
            }

        case .failed(let message):
            VStack(alignment: .leading, spacing: 6) {
                Label("自配对未完成", systemImage: "exclamationmark.triangle.fill")
                    .font(.headline)
                    .foregroundColor(.red)
                Text(message)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.vertical, 4)

            Button("重新尝试本机自配对") {
                controller.reset()
                controller.start()
            }
        }
    }
}

// MARK: - Sanitized Diagnostic Report Export Sheet

struct LCSanitizedReportSheet: View {
    let reportText: String
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        NavigationView {
            ScrollView {
                Text(reportText)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle("脱敏诊断日志")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(copied ? "已复制" : "复制") {
                        UIPasteboard.general.string = reportText
                        copied = true
                    }
                }
            }
        }
    }
}
