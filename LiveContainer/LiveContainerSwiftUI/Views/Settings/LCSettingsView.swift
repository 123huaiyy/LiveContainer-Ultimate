//
//  LCSettingsView.swift
//  LiveContainerSwiftUI
//
//  Created by s s on 2024/8/21.
//

import Foundation
import SwiftUI
import UserNotifications
import NetworkExtension

enum JITEnablerType : Int, CaseIterable, Identifiable {
    var id: Int { rawValue }
    case SideJITServer = 0
    case StikJIT = 1
    case JITStreamerEBLegacy = 2
    case StikJITLC = 3
    case SideStore = 4
    case StosDebug = 5
    case StosDebugLC = 6
    case StikJITHeadless = 7
    case StikDebugBuiltIn = 8

    static var availableCases: [JITEnablerType] {
        var cases: [JITEnablerType] = []
#if LC_ENABLE_BUILTIN_STIKJIT
        if #available(iOS 17.4, *) {
            cases.append(.StikDebugBuiltIn)
            cases.append(.StikJITHeadless)
        }
#endif
        cases.append(contentsOf: [
            .StikJIT,
            .StikJITLC,
            .StosDebug,
            .StosDebugLC,
            .SideStore,
            .JITStreamerEBLegacy,
            .SideJITServer
        ])
        return cases
    }

    var displayName: String {
        switch self {
        case .StikDebugBuiltIn: "StikDebug (内置 3.4.0 · 自动脚本/协议拦截)".loc
        case .StikJITHeadless: "StikJIT (内置 · 纯净快速)".loc
        case .StikJIT: "StikDebug (外置备用)".loc
        case .StikJITLC: "StikDebug (Another LiveContainer/Multitask)"
        case .StosDebug: "StosDebug"
        case .StosDebugLC: "StosDebug (Another LiveContainer/Multitask)"
        case .SideStore: "SideStore"
        case .JITStreamerEBLegacy: "JitStreamer-EB (Relaunch)"
        case .SideJITServer: "SideJITServer/JITStreamer 2.0"
        }
    }
}

struct LCSettingsView: View {
    @State var errorShow = false
    @State var errorInfo = ""
    @State var successShow = false
    @State var successInfo = ""

    @State private var certificateDataFound = false
    @State private var showLanguageRestart = false
    @AppStorage("LCAppLanguage", store: LCUtils.appGroupUserDefault) private var appLanguage = ""
    
    @StateObject private var certificateImportAlert = YesNoHelper()
    @StateObject private var certificateImportFromBuiltInSideStoreAlert = YesNoHelper()
    @StateObject private var certificateRemoveAlert = YesNoHelper()
    @StateObject private var certificateImportFileAlert = AlertHelper<URL>()
    @StateObject private var certificateImportPasswordAlert = InputHelper()
    
    @AppStorage("LCFrameShortcutIcons") var frameShortIcon = false
    @AppStorage("LCSwitchAppWithoutAsking") var silentSwitchApp = false
    @AppStorage("LCOpenWebPageWithoutAsking") var silentOpenWebPage = false
    @AppStorage("LCDontSignApp", store: LCUtils.appGroupUserDefault) var dontSignApp = false
    @AppStorage("LCStrictHiding", store: LCUtils.appGroupUserDefault) var strictHiding = false
    @AppStorage("LCAppListLayout", store: LCUtils.appGroupUserDefault) private var appListLayout = LCAppListLayout.initial
    @AppStorage("LCIconColumns", store: LCUtils.appGroupUserDefault) private var iconColumns = LCAppGridLayout.defaultColumns
    @AppStorage("darkModeIcon", store: LCUtils.appGroupUserDefault) var darkModeIcon = false
    
    @AppStorage("LCSideJITServerAddress", store: LCUtils.appGroupUserDefault) var sideJITServerAddress : String = ""
    @AppStorage("LCDeviceUDID", store: LCUtils.appGroupUserDefault) var deviceUDID: String = ""
    @AppStorage("LCJITEnablerType", store: LCUtils.appGroupUserDefault) var JITEnabler: JITEnablerType = LCEditionInfo.defaultJITEnabler
    
    @State var store : Store = .Unknown
    
    @AppStorage("LCLoadTweaksToSelfv2") var injectToLCItelf = false
    @AppStorage(LCBuiltInModulesManager.animeThemeEnabledKey) var builtInAnimeThemeEnabled = true
    @AppStorage(LCBuiltInModulesManager.modHubEnabledKey) var builtInModHubEnabled = true
    @AppStorage("LCIgnoreJITOnLaunch") var ignoreJITOnLaunch = false
    @AppStorage("LCSelected32BitEmulator", store: LCUtils.appGroupUserDefault) var selected32BitEmulator : String = ""
    @AppStorage("LCKeepSelectedWhenQuit") var keepSelectedWhenQuit = false
    @AppStorage("LCWaitForDebugger") var waitForDebugger = false
    @AppStorage("LCSharePrivateDataWithLiveProcess") var sharePrivateDataWithLiveProcess = false
    @AppStorage("BKNoWatchdogs") var disableLiveProcessWatchdog = false
    
    @EnvironmentObject private var sharedModel : SharedModel
    @ObservedObject private var backgroundKeepAlive = LCBackgroundKeepAliveManager.shared
    @ObservedObject private var themeObserver = LCBuiltInThemeObserver.shared
    
    @State private var isViewAppeared = false
    @State private var pairingStatus: LCPairingFileStatus? = nil
    
    let storeName = LCUtils.getStoreName()
    
    init() {
        _certificateDataFound = State(initialValue: LCSharedUtils.certificatePassword() != nil)
        _store = State(initialValue: LCUtils.store())
    }
    
    var body: some View {
        NavigationView {
            Form {
                languageSection
                Section {
                    NavigationLink("Max · LocalDevVPN") { LCMaxTunnelView() }
                }

                Section {
                    NavigationLink {
                        LCLazyNavigationDestination {
                            LCPerformanceJITCenterView()
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Label("性能与 JIT 中心".loc, systemImage: "gauge.with.dots.needle.67percent")
                                .font(.headline)
                            Text(LCEditionInfo.editionName + " · " + "内存权限核对 / 配对与 DDI / 脚本管理".loc)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .padding(.vertical, 2)
                    }

                    if UserDefaults.sideStoreExist() {
                        Button {
                            LCUtils.openSideStoreWithLoopbackCheck(autoRefreshAll: true)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Label("一键刷新 SideStore".loc, systemImage: "arrow.triangle.2.circlepath.circle.fill")
                                Text(LCLoopbackPolicy.isSideStoreAutoCheckEnabled ? "已开启回环预检，按回环策略连接".loc : "直接进入 SideStore 刷新，不自动跳转 VPN".loc)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .padding(.vertical, 2)
                        }
                    }

                    NavigationLink {
                        LCLazyNavigationDestination {
                            LCLoopbackProxyGuideView()
                        }
                    } label: {
                        Label("本地回环检测与代理共存 / 流量指南".loc, systemImage: "network.badge.shield.half.filled")
                    }

                    Toggle(isOn: Binding(
                        get: { backgroundKeepAlive.isEnabled },
                        set: { backgroundKeepAlive.setEnabled($0) }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Label("后台保活（防杀后台）".loc, systemImage: backgroundKeepAlive.isActive ? "bolt.heart.fill" : "bolt.heart")
                            Text((backgroundKeepAlive.isEnabled
                                  ? (backgroundKeepAlive.isActive
                                     ? "已开启 · 静音保活运行中（不打断其他 App 音频）"
                                     : "已开启 · 正在激活后台静音会话")
                                  : "开启后切出 LiveContainer / 挂机 / 多任务时不易被系统挂起").loc)
                                .font(.caption)
                                .foregroundColor(backgroundKeepAlive.isActive ? .green : .secondary)
                        }
                        .padding(.vertical, 2)
                    }
                    .tint(themeObserver.tintColor ?? .green)
                } header: {
                    Text("Ultimate 性能增强".loc)
                }

                if LCBuiltInModulesManager.hasAnyBuiltInModule {
                    Section {
                        if LCBuiltInModulesManager.isAnimeThemeBundled {
                            Toggle(isOn: $builtInAnimeThemeEnabled) {
                                Label("启用二次元美化界面（关掉即切回原版）".loc, systemImage: "sparkles")
                            }
                            .onChange(of: builtInAnimeThemeEnabled) { newVal in
                                LCBuiltInModulesManager.isAnimeThemeEnabled = newVal
                            }
                        }
                        if LCBuiltInModulesManager.isModHubBundled {
                            Toggle(isOn: $builtInModHubEnabled) {
                                Label("启用 Mod 工坊悬浮球（LCModHub）".loc, systemImage: "puzzlepiece.extension.fill")
                            }
                            .onChange(of: builtInModHubEnabled) { newVal in
                                LCBuiltInModulesManager.isModHubEnabled = newVal
                            }
                        }
                        if LCBuiltInModulesManager.isQuickSwitcherBundled {
                            LCQuickSwitcherModuleSettingsView()
                        }
                    } header: {
                        Text("内置主题与 Mod 模块".loc)
                    } footer: {
                        Text("本版本已原生内嵌 LCAnimeTheme 美化模块与 LCModHub Mod 工坊模块，启动第 1 帧直接进入二次元界面（无原版闪烁）。随时可关闭开关无损切回纯原版界面，或再切回二次元主题。".loc)
                    }
                }

                if sharedModel.multiLCStatus != 2 {
                    Section{
                        if !certificateDataFound {
                            Button {
                                Task{ await importCertificate() }
                            } label: {
                                Text("lc.settings.importCertificate".loc)
                            }
                        } else {
                            Button {
                                Task{ await removeCertificate() }
                            } label: {
                                Text("lc.settings.removeCertificate".loc)
                            }
                        }
                        if store == .AltStore || store == .SideStore {
                            Button {
                                Task{ await importCertificateFromSideStore() }
                            } label: {
                                if certificateDataFound {
                                    Text("lc.settings.refreshCertificateFromStore %@".localizeWithFormat(storeName))
                                } else {
                                    Text("lc.settings.importCertificateFromStore %@".localizeWithFormat(storeName))
                                }
                            }
                        }
                        
                        NavigationLink {
                            LCLazyNavigationDestination {
                                LCJITLessDiagnoseView()
                            }
                        } label: {
                            Text("lc.settings.jitlessDiagnose".loc)
                        }

                    } header: {
                        Text("lc.settings.jitLess".loc)
                    } footer: {
                        Text("lc.settings.jitLessDesc".loc)
                    }
                }
                if LCSharedUtils.appGroupID() != nil {
                    Section{
                        NavigationLink {
                            LCLazyNavigationDestination {
                                LCMultiLCManagementView()
                            }
                        } label: {
                            if sharedModel.multiLCStatus == 0 {
                                Text("lc.settings.multiLC".loc)
                            } else if sharedModel.multiLCStatus == 2 {
                                Text("lc.settings.multiLCIsSecond".loc)
                            }
                            
                        }
                        .disabled(sharedModel.multiLCStatus == 2)
                        
                        if(sharedModel.multiLCStatus == 2) {
                            NavigationLink {
                                LCLazyNavigationDestination {
                                    LCJITLessDiagnoseView()
                                }
                            } label: {
                                Text("lc.settings.jitlessDiagnose".loc)
                            }
                        }
                    } footer: {
                        Text("lc.settings.multiLCDesc".loc)
                    }
                }
                
                if #available(iOS 16.1, *) {
                    Section {
                        NavigationLink {
                            LCLazyNavigationDestination {
                                LCMultitaskSettingView()
                            }
                        } label: {
                            Text("lc.appBanner.multitask".loc)
                        }
                    } footer: {
                        Text("lc.settings.multitaskDesc".loc)
                    }
                }
                
                Section {
                    if JITEnabler == .SideJITServer || JITEnabler == .JITStreamerEBLegacy {
                        HStack {
                            Text("lc.settings.JitAddress".loc)
                            Spacer()
                            TextField(JITEnabler == .SideJITServer ? "http://x.x.x.x:8080" : "http://[fd00::]:9172", text: $sideJITServerAddress)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    if JITEnabler == .SideJITServer {
                        HStack {
                            Text("lc.settings.JitUDID".loc)
                            Spacer()
                            TextField("", text: $deviceUDID)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    Picker(selection: $JITEnabler) {
                        ForEach(JITEnablerType.availableCases) { enablerType in
                            Text(enablerType.displayName).tag(enablerType)
                        }
                    } label: {
                        Text("lc.settings.jitEnabler".loc)
                    }
                    if JITEnabler == .StikJITHeadless || JITEnabler == .StikDebugBuiltIn {
                        HStack {
                            Text("内置 StikJIT / StikDebug 配对状态".loc)
                            Spacer()
                            if let pairingStatus {
                                Text(pairingStatus.summaryText)
                                    .font(.caption)
                                    .foregroundColor(pairingStatus.isReadyForBuiltInStikJIT ? .green : .orange)
                                    .multilineTextAlignment(.trailing)
                            } else {
                                Text("检测中...".loc)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        if UserDefaults.stikDebugExist() {
                            Button {
                                LCUtils.openStikDebug(multitask: true)
                            } label: {
                                Label("打开内置 StikDebug 3.4.0（多任务浮窗）".loc, systemImage: "ladybug.fill")
                            }
                        }
                        NavigationLink {
                            LCLazyNavigationDestination {
                                LCOnDevicePairingView()
                            }
                        } label: {
                            Label("iOS 27 本机无线自配对（免电脑）".loc, systemImage: "iphone.radiowaves.left.and.right")
                        }
                        NavigationLink {
                            LCLazyNavigationDestination {
                                LCPerformanceJITCenterView()
                            }
                        } label: {
                            Text("管理配对文件、DDI、LocalDevVPN 与游戏脚本".loc)
                        }
                    }

                } header: {
                    Text("JIT")
                } footer: {
                    Text("lc.settings.JitDesc".loc)
                }
                
                Section {
                    Picker(selection: $selected32BitEmulator) {
                        ForEach(sharedModel.arm32EmuApps, id: \.self) { app in
                            Text("lc.common.none".loc).tag("")
                            Text(app.appInfo.displayName()).tag(app.appInfo.relativeBundlePath!)
                        }
                    } label: {
                        Text("lc.settings.selected32BitEmulator".loc)
                    }


                    NavigationLink("lc.addOns.title".loc) {
                        LCAddOnsView()
                    }

                }
                
                Section{
                    NavigationLink("lc.addOns.tabs".loc) {
                        LCTabManagementView()
                    }
                    Picker("lc.appList.layout".loc, selection: $appListLayout) {
                        ForEach(LCAppListLayout.allCases, id: \.self) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    if appListLayout == .grid {
                        Stepper("lc.settings.iconColumns %lld".localizeWithFormat(iconColumns), value: $iconColumns, in: 3...(SharedModel.isPhone ? 6 : 10))
                    }

                    if #available(iOS 18.0, *) {
                        Toggle(isOn: $darkModeIcon) {
                            Text("lc.settings.darkModeIcon".loc)
                        }
                    }
                    
                } header: {
                    Text("lc.settings.interface".loc)
                }
                Section{
                    Toggle(isOn: $frameShortIcon) {
                        Text("lc.settings.FrameIcon".loc)
                    }
                } header: {
                    Text("lc.common.miscellaneous".loc)
                } footer: {
                    Text("lc.settings.FrameIconDesc".loc)
                }
                
                Section {
                    Toggle(isOn: $silentSwitchApp) {
                        Text("lc.settings.silentSwitchApp".loc)
                    }
                } footer: {
                    Text("lc.settings.silentSwitchAppDesc".loc)
                }
                
                Section {
                    Toggle(isOn: $silentOpenWebPage) {
                        Text("lc.settings.silentOpenWebPage".loc)
                    }
                } footer: {
                    Text("lc.settings.silentOpenWebPageDesc".loc)
                }
                
                if sharedModel.isHiddenAppUnlocked {
                    Section {
                        Toggle(isOn: $strictHiding) {
                            Text("lc.settings.strictHiding".loc)
                        }
                    } footer: {
                        Text("lc.settings.strictHidingDesc".loc)
                    }
                }
                
                Section {
                    Toggle(isOn: $dontSignApp) {
                        Text("lc.settings.dontSign".loc)
                    }
                } footer: {
                    Text("lc.settings.dontSignDesc".loc)
                }

                Section {
                    Button {
                        clearNotifications()
                    } label: {
                        Text("lc.settings.clearNotifications".loc)
                    }
                }

                Section {
                    if sharedModel.multiLCStatus != 2 {
                        NavigationLink {
                            LCLazyNavigationDestination {
                                LCStorageManagementView()
                            }
                        } label: {
                            Text("lc.settings.storageManagement".loc)
                        }
                    }
                    NavigationLink {
                        LCLazyNavigationDestination {
                            LCDataManagementView()
                        }
                    } label: {
                        Text("lc.settings.dataManagement".loc)
                    }
                }
                
                Section {
                    HStack {
                        Image("GitHub")
                        Button("LiveContainer/LiveContainer") {
                            openGitHub()
                        }
                    }
                    HStack {
                        Image("Twitter")
                        Button("khanhduytran0") {
                            openTwitter()
                        }
                    }
                    HStack {
                        Image("GitHub")
                        Button("Huge_Black") {
                            openGitHub2()
                        }
                    }
                } header: {
                    Text("lc.settings.about".loc)
                } footer: {
                    Text("lc.settings.warning".loc)
                }
                
                VStack{
                    Text(LCUtils.getVersionInfo())
                        .foregroundStyle(.gray)
                        .onTapGesture(count: 5) {
                            sharedModel.developerMode = true
                        }
                }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    .background(Color(UIColor.systemGroupedBackground))
                    .listRowInsets(EdgeInsets())
                
                if sharedModel.developerMode {
                    Section {
                        Toggle(isOn: $injectToLCItelf) {
                            Text("lc.settings.injectLCItself".loc)
                        }
                        Toggle(isOn: $ignoreJITOnLaunch) {
                            Text("Ignore JIT on Launching App")
                        }
                        Toggle(isOn: $keepSelectedWhenQuit) {
                            Text("Keep Selected App when Quit")
                        }
                        Toggle(isOn: $waitForDebugger) {
                            Text("Wait For Debugger")
                        }
                        Toggle(isOn: $sharePrivateDataWithLiveProcess) {
                            Text("Allow Private Data access from LiveProcess")
                        }
                        Toggle(isOn: $disableLiveProcessWatchdog) {
                            Text("Disable LiveProcess watchdog termination")
                        }
                        Button {
                            export()
                        } label: {
                            Text("Export Cert")
                        }
                        Button {
                            exportDyld()
                        } label: {
                            Text("Export Dyld")
                        }
                        Button {
                            Task { await nukeSideStore() }
                        } label: {
                            Text("Nuke SideStore")
                        }
                        Button {
                            exportMainBundle()
                        } label: {
                            Text("Export Main Bundle")
                        }
                        Button {
                            resetSymbolOffsets()
                        } label: {
                            Text("Reset Symbol Offsets")
                        }
                        Button {
                            presentFLEXOverlay()
                        } label: {
                            Text("Show FLEX Overlay")
                        }
                        .disabled(NSClassFromString("FLEXManager") == nil)
                    } header: {
                        Text("Developer Settings")
                    } footer: {
                        Text("lc.settings.injectLCItselfDesc".loc)
                    }
                }
            }
            .tint(themeObserver.tintColor)
            .navigationBarTitle("lc.tabView.settings".loc)
            .alert("lc.settings.restartForLanguage".loc, isPresented: $showLanguageRestart) {
                Button("lc.settings.reopenNow".loc) {
                    LCSharedUtils.launchToGuestApp(withClassicMode: 0)
                }
                Button("lc.settings.reopenLater".loc, role: .cancel) {}
            }
            .alert("lc.common.error".loc, isPresented: $errorShow){
            } message: {
                Text(errorInfo)
            }
            .alert("lc.common.success".loc, isPresented: $successShow){
            } message: {
                Text(successInfo)
            }
            .alert("lc.settings.importCertificate".loc, isPresented: $certificateImportAlert.show) {
                Button {
                    certificateImportAlert.close(result: true)
                } label: {
                    Text("lc.common.ok".loc)
                }

                Button("lc.common.cancel".loc, role: .cancel) {
                    certificateImportAlert.close(result: false)
                }
            } message: {
                Text("lc.settings.importCertificateDesc".loc)
            }
            .alert("lc.settings.removeCertificate".loc, isPresented: $certificateRemoveAlert.show) {
                Button(role: .destructive) {
                    certificateRemoveAlert.close(result: true)
                } label: {
                    Text("lc.common.ok".loc)
                }

                Button("lc.common.cancel".loc, role: .cancel) {
                    certificateRemoveAlert.close(result: false)
                }
            } message: {
                Text("lc.settings.removeCertificateDesc".loc)
            }
            .alert("lc.settings.importCertFromBuiltinSideStore".loc, isPresented: $certificateImportFromBuiltInSideStoreAlert.show) {
                Button {
                    certificateImportFromBuiltInSideStoreAlert.close(result: true)
                } label: {
                    Text("lc.common.ok".loc)
                }
                Button("lc.common.cancel".loc, role: .cancel) {
                    certificateImportFromBuiltInSideStoreAlert.close(result: false)
                }
            } message: {
                Text("lc.settings.importCertFromBuiltinSideStoreDesc".loc)
            }
            .betterFileImporter(isPresented: $certificateImportFileAlert.show, types: [.p12], multiple: false, callback: { fileUrls in
                certificateImportFileAlert.close(result: fileUrls[0])
            }, onDismiss: {
                certificateImportFileAlert.close(result: nil)
            })
            .textFieldAlert(
                isPresented: $certificateImportPasswordAlert.show,
                title: "lc.settings.importCertificateInputPassword".loc,
                text: $certificateImportPasswordAlert.initVal,
                placeholder: "",
                action: { newText in
                    certificateImportPasswordAlert.close(result: newText)
                },
                actionCancel: {_ in
                    certificateImportPasswordAlert.close(result: nil)
                    certificateImportPasswordAlert.show = false
                }
            )
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .onAppear() {
            backgroundKeepAlive.ensureActiveIfEnabled()
            refreshPairingStatusAsync()
            if !isViewAppeared {
                guard sharedModel.selectedTab == "settings", let link = sharedModel.settingsDeepLink else { return }
                sharedModel.settingsDeepLink = nil
                handleURL(url: link)
                isViewAppeared = true
            }
        }
        .onChange(of: sharedModel.selectedTab) { newTab in
            if newTab == "settings" {
                refreshPairingStatusAsync()
            }
        }
        .onChange(of: JITEnabler) { _ in
            refreshPairingStatusAsync()
        }
        .onChange(of: sharedModel.settingsDeepLink) { link in
            guard sharedModel.selectedTab == "settings", let link else { return }
            sharedModel.settingsDeepLink = nil
            handleURL(url: link)
        }
    }

    private var languageSection: some View {
        Section {
            Picker(selection: $appLanguage) {
                Text("lc.settings.followSystemLanguage".loc).tag("")
                ForEach(LCSharedUtils.supportedAppLanguages(), id: \.self) { language in
                    Text(Locale(identifier: language).localizedString(forIdentifier: language) ?? language)
                        .tag(language)
                }
            } label: {
                Label("lc.settings.appLanguage".loc, systemImage: "globe")
            }
        } footer: {
            Text("lc.settings.appLanguageFooter".loc)
        }
        .onChange(of: appLanguage) { _ in
            showLanguageRestart = true
        }
    }

    private func refreshPairingStatusAsync() {
        guard JITEnabler == .StikJITHeadless || JITEnabler == .StikDebugBuiltIn else {
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let status = LCPairingFileManager.inspectStatus()
            DispatchQueue.main.async {
                self.pairingStatus = status
            }
        }
    }
    
    func openGitHub() {
        UIApplication.shared.open(URL(string: "https://github.com/LiveContainer/LiveContainer")!)
    }
    
    func openGitHub2() {
        UIApplication.shared.open(URL(string: "https://github.com/hugeBlack")!)
    }
    
    func openTwitter() {
        UIApplication.shared.open(URL(string: "https://twitter.com/khanhduytran0")!)
    }

    func clearNotifications() {
        let notificationCenter = UNUserNotificationCenter.current()
        notificationCenter.removeAllDeliveredNotifications()
        notificationCenter.removeAllPendingNotificationRequests()
        if #available(iOS 16.0, *) {
            notificationCenter.setBadgeCount(0)
        } else {
            UIApplication.shared.applicationIconBadgeNumber = 0
        }
    }

    func export() {
        let fileManager = FileManager.default
        let documentsURL = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first!
        
        // 1. Copy embedded.mobileprovision from the main bundle to Documents
        if let embeddedURL = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision") {
            let destinationURL = documentsURL.appendingPathComponent("embedded.mobileprovision")
            do {
                try fileManager.copyItem(at: embeddedURL, to: destinationURL)
                print("Successfully copied embedded.mobileprovision to Documents.")
            } catch {
                print("Error copying embedded.mobileprovision: \(error)")
            }
        } else {
            print("embedded.mobileprovision not found in the main bundle.")
        }
        
        // 2. Read "certData" from UserDefaults and save to cert.p12 in Documents
        if let certData = LCUtils.certificateData() {
            let certFileURL = documentsURL.appendingPathComponent("cert.p12")
            do {
                try certData.write(to: certFileURL)
                print("Successfully wrote certData to cert.p12 in Documents.")
            } catch {
                print("Error writing certData to cert.p12: \(error)")
            }
        } else {
            print("certData not found in UserDefaults.")
        }
        
        // 3. Read "certPassword" from UserDefaults and save to pass.txt in Documents
        if let certPassword = LCSharedUtils.certificatePassword() {
            let passwordFileURL = documentsURL.appendingPathComponent("pass.txt")
            do {
                try certPassword.write(to: passwordFileURL, atomically: true, encoding: .utf8)
                print("Successfully wrote certPassword to pass.txt in Documents.")
            } catch {
                print("Error writing certPassword to pass.txt: \(error)")
            }
        } else {
            print("certPassword not found in UserDefaults.")
        }
    }
    
    func exportMainBundle() {
        let url = Bundle.main.bundleURL
        let fileManager = FileManager.default
        let documentsURL = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first!
        do {
            let destinationURL = documentsURL.appendingPathComponent(url.lastPathComponent)
            try fileManager.copyItem(at: url, to: destinationURL)
            print("Successfully copied main bundle to Documents.")
        } catch {
            print("Error copying main bundle \(error)")
        }
    }
    
    func resetSymbolOffsets() {
        LCUtils.appGroupUserDefault.removeObject(forKey: "symbolOffsetCache")
    }
    
    func presentFLEXOverlay() {
        let manager = (NSClassFromString("FLEXManager") as? NSObject.Type)?.perform(NSSelectorFromString("sharedManager"))
            .takeUnretainedValue() as? NSObject
        manager?.perform(NSSelectorFromString("showExplorer"))
    }
    
    func importCertificate() async {
        guard let doImport = await certificateImportAlert.open(), doImport else {
            return
        }
        guard let certificateURL = await certificateImportFileAlert.open() else {
            return
        }
        guard let certificatePassword = await certificateImportPasswordAlert.open() else {
            return
        }
        let certificateData : Data
        do {
            certificateData = try Data(contentsOf: certificateURL)
        } catch {
            errorInfo = error.localizedDescription
            errorShow = true
            return
        }
        
        guard let certTeamId = LCUtils.getCertTeamId(withKeyData: certificateData, password: certificatePassword),
              certTeamId == LCSharedUtils.teamIdentifier() else {
            errorInfo = "lc.settings.invalidCertError".loc
            errorShow = true
            return
        }

        LCUtils.appGroupUserDefault.set(certificateData, forKey: "LCCertificateData")
        LCUtils.appGroupUserDefault.set(certificatePassword, forKey: "LCCertificatePassword")
        LCUtils.appGroupUserDefault.set(NSDate.now, forKey: "LCCertificateUpdateDate")
        certificateDataFound = true

        UserDefaults.standard.set(LCSharedUtils.appGroupID(), forKey: "LCAppGroupID")
    }
    
    func importCertificateFromSideStore() async {
        if UserDefaults.sideStoreExist() {
            if let ans = await certificateImportFromBuiltInSideStoreAlert.open(), ans {
                let query: [String: Any] = [
                    kSecClass as String: kSecClassGenericPassword,
                    kSecAttrAccount as String: "signingCertificate",
                    kSecReturnData as String: true,
                    kSecMatchLimit as String: kSecMatchLimitOne,
                    kSecAttrService as String: "com.kdt.livecontainer",
                    kSecAttrSynchronizable as String: kSecAttrSynchronizableAny
                ]
                
                var item: CFTypeRef?
                let status = SecItemCopyMatching(query as CFDictionary, &item)
                
                guard status == errSecSuccess else {
                    if status == errSecItemNotFound {
                        errorInfo = "lc.settings.importCertFromBuiltinSideStore.certNotFounndErr".loc
                        errorShow = true
                    } else {
                        errorInfo = "Keychain read error: \(status)"
                        errorShow = true
                    }
                    return
                }
                
                guard let data = item as? Data else {
                    errorInfo = "Failed to decode certificate data"
                    errorShow = true
                    return
                }
                
                let passwordQuery: [String: Any] = [
                    kSecClass as String: kSecClassGenericPassword,
                    kSecAttrAccount as String: "signingCertificatePassword",
                    kSecReturnData as String: true,
                    kSecMatchLimit as String: kSecMatchLimitOne,
                    kSecAttrService as String: "com.kdt.livecontainer",
                    kSecAttrSynchronizable as String: kSecAttrSynchronizableAny
                ]
                
                var passwordItem: CFTypeRef?
                let passwordStatus = SecItemCopyMatching(passwordQuery as CFDictionary, &passwordItem)
                var password = ""
                if passwordStatus == errSecSuccess,
                   let passwordData = passwordItem as? Data,
                   let pwd = String(data: passwordData, encoding: .utf8) {
                    password = pwd
                }
                
                onSideStoreCertificateCallback(certificateData: data, password: password)
                
                return
            }
        }
        
        let storeScheme : String
        if store == .AltStore {
            storeScheme = "altstore-classic"
        } else {
            storeScheme = "sidestore"
        }
        
        guard let url = URL(string: "\(storeScheme.lowercased())://certificate?callback_template=livecontainer%3A%2F%2Fcertificate%3Fcert%3D%24%28BASE64_CERT%29%26password%3D%24%28PASSWORD%29") else {
            errorInfo = "Failed to initialize certificate import URL."
            errorShow = true
            return
        }
        await UIApplication.shared.open(url)
    }
    func onSideStoreCertificateCallback(certificateData: Data, password: String) {
        LCUtils.appGroupUserDefault.set(certificateData, forKey: "LCCertificateData")
        LCUtils.appGroupUserDefault.set(password, forKey: "LCCertificatePassword")
        LCUtils.appGroupUserDefault.set(NSDate.now, forKey: "LCCertificateUpdateDate")
        certificateDataFound = true
    }
    
    func removeCertificate() async {
        guard let doRemove = await certificateRemoveAlert.open(), doRemove else {
            return
        }

        LCUtils.appGroupUserDefault.set(nil, forKey: "LCCertificateData")
        LCUtils.appGroupUserDefault.set(nil, forKey: "LCCertificatePassword")
        LCUtils.appGroupUserDefault.set(nil, forKey: "LCCertificateUpdateDate")
        certificateDataFound = false

        UserDefaults.standard.set(nil, forKey: "LCAppGroupID")
    }
    
    func nukeSideStore() async {
        guard let doRemove = await certificateRemoveAlert.open(), doRemove else {
            return
        }
        do {
            let fm = FileManager.default
            let sidestoreAppGroupURL = LCPath.lcGroupDocPath.deletingLastPathComponent()
            try fm.removeItem(at: sidestoreAppGroupURL.appendingPathComponent("Database"))
            try fm.removeItem(at: sidestoreAppGroupURL.appendingPathComponent("Apps"))
        } catch {
            print("wtf \(error)")
        }
    }
    
    func exportDyld() {
        let url = URL(fileURLWithPath: "/usr/lib/dyld")
        let fileManager = FileManager.default
        let documentsURL = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first!
        do {
            let destinationURL = documentsURL.appendingPathComponent(url.lastPathComponent)
            try fileManager.copyItem(at: url, to: destinationURL)
            print("Successfully copied dyld to Documents.")
        } catch {
            print("Error copying dyld \(error)")
        }
    }
    
    func handleURL(url: URL) {
        if url.host == "certificate" {
            if let components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                let queryItems = components.queryItems?.reduce(into: [String: String]()) { $0[$1.name.lowercased()] = $1.value } ?? [:]
                guard let encodedCert = queryItems["cert"]?.removingPercentEncoding,
                      let password = queryItems["password"],
                      let certData = Data(base64Encoded: encodedCert)
                else { return }
                
                onSideStoreCertificateCallback(certificateData: certData, password: password)
                
            }
        }
    }
}

private struct LCQuickSwitcherModuleSettingsView: View {
    @AppStorage("LCGuestFloatingSwitcherEnabled", store: LCUtils.appGroupUserDefault) private var guestFloatingSwitcherEnabled = true
    @AppStorage("LCGuestFloatingSwitcherTriggerV2", store: LCUtils.appGroupUserDefault) private var guestFloatingSwitcherTriggerMode = 0
    @AppStorage("LCGuestFloatingSwitcherStartVisible", store: LCUtils.appGroupUserDefault) private var guestFloatingSwitcherStartVisible = false
    @AppStorage("LCGuestFloatingSwitcherDiag", store: LCUtils.appGroupUserDefault) private var guestFloatingSwitcherDiag = ""
    @ObservedObject private var themeObserver = LCBuiltInThemeObserver.shared

    var body: some View {
        Toggle(isOn: $guestFloatingSwitcherEnabled) {
            VStack(alignment: .leading, spacing: 2) {
                Label("lc.settings.floatingSwitcher".loc, systemImage: "circle.circle.fill")
                Text("lc.settings.floatingSwitcherDesc".loc)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.vertical, 2)
        }
        .tint(themeObserver.tintColor ?? .blue)

        if guestFloatingSwitcherEnabled {
            if #available(iOS 16.1, *) {
                LCQuickSwitcherTaskToggle()
            }
            Picker(selection: $guestFloatingSwitcherTriggerMode) {
                Text("lc.settings.floatingSwitcherTrigger.doubleTap".loc).tag(0)
                Text("lc.settings.floatingSwitcherTrigger.twoFingerHold".loc).tag(3)
                Text("lc.settings.floatingSwitcherTrigger.threeFingerTap".loc).tag(4)
                Text("lc.settings.floatingSwitcherTrigger.edgeSwipe".loc).tag(1)
                Text("lc.settings.floatingSwitcherTrigger.both".loc).tag(2)
            } label: {
                Label("lc.settings.floatingSwitcherTrigger".loc, systemImage: "hand.draw")
            }

            Toggle(isOn: $guestFloatingSwitcherStartVisible) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("lc.settings.floatingSwitcherStartVisible".loc, systemImage: "eye.circle")
                    Text("lc.settings.floatingSwitcherStartVisibleDesc".loc)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(.vertical, 2)
            }
            .tint(themeObserver.tintColor ?? .blue)

            if !guestFloatingSwitcherDiag.isEmpty {
                Text(guestFloatingSwitcherDiag)
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundColor(.secondary)
                    .textSelection(.enabled)
            }
        }
    }
}

// Max uses the system configuration belonging to its own embedded appex only.
@MainActor
private struct LCMaxTunnelView: View {
    @Environment(\.scenePhase) private var phase
    @State private var manager: NETunnelProviderManager?
    @State private var status: NEVPNStatus = .invalid
    @State private var busy = false
    @State private var errorText: String?
    @State private var checked = false
    @State private var confirm = false
    private var providerID: String? {
        guard let dir = Bundle.main.builtInPlugInsURL,
              let ext = Bundle(url: dir.appendingPathComponent("TunnelProv.appex")),
              let id = ext.bundleIdentifier, let parent = Bundle.main.bundleIdentifier,
              id.hasPrefix(parent + ".") else { return nil }
        return id
    }
    private var description: String {
        if !checked { return "尚未读取系统状态" }
        switch status {
        case .connected: return "已连接"
        case .connecting: return "正在连接"
        case .reasserting: return "正在恢复连接"
        case .disconnecting: return "正在断开"
        case .disconnected: return "已断开"
        default: return "未配置或不可用"
        }
    }
    var body: some View {
        Form {
            Section("系统隧道") {
                Text(description)
                Text(providerID ?? "未找到 TunnelProv，签名时可能已移除扩展。").font(.caption)
                if let message = errorText { Text(message).foregroundColor(.red) }
                Button("重新检查") { Task { await perform(start: false) } }.disabled(busy)
                if status == .connected || status == .connecting || status == .reasserting {
                    Button("断开本隧道") { manager?.connection.stopVPNTunnel() }.disabled(busy)
                } else {
                    Button("授权并连接") { confirm = true }
                        .disabled(busy || !checked || status == .disconnecting || providerID == nil)
                }
            }
            Section("实验说明") {
                Text("需要具备网络扩展权限的签名。免费账号不支持。首次启用需通过系统 VPN 授权。连接状态来自 iOS，续签结果需另行验证。")
                Text("使用 LocalDevVPN 源码 · SideStore Team、Stossy11、Magesh K。Max 集成了独立扩展和控制页。")
                Link("LocalDevVPN 源码和许可", destination: URL(string: "https://github.com/jkcoxson/LocalDevVPN")!)
            }
        }
        .navigationTitle("Max · LocalDevVPN")
        .task { await perform(start: false) }
        .onChange(of: phase) { value in
            if value == .active { Task { await perform(start: false) } }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NEVPNStatusDidChange)) { _ in
            if let current = manager { status = current.connection.status }
        }
        .alert("请先断开其他 VPN，继续连接 Max？", isPresented: $confirm) {
            Button("取消", role: .cancel) {}
            Button("继续") { Task { await perform(start: true) } }
        }
    }
    private func perform(start: Bool) async {
        guard !busy, let id = providerID else { return }
        busy = true
        errorText = nil
        defer { busy = false }
        do {
            let configs = try await NETunnelProviderManager.loadAllFromPreferences()
            let current = configs.first {
                ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == id
            }
            manager = current
            checked = true
            status = current?.connection.status ?? .invalid
            guard start, status == .invalid || status == .disconnected else { return }
            let selected = current ?? NETunnelProviderManager()
            if current == nil || !selected.isEnabled || status == .invalid {
                let config = NETunnelProviderProtocol()
                config.providerBundleIdentifier = id
                config.serverAddress = "LocalDevVPN"
                selected.protocolConfiguration = config
                selected.localizedDescription = "LiveContainer Max · LocalDevVPN"
                selected.isEnabled = true
                try await selected.saveToPreferences()
                try await selected.loadFromPreferences()
            }
            manager = selected
            try selected.connection.startVPNTunnel()
            status = selected.connection.status
        } catch {
            let e = error as NSError
            errorText = "\(e.domain) (\(e.code)) · \(e.localizedDescription)"
            if !start { manager = nil; checked = false; status = .invalid }
        }
    }
}
