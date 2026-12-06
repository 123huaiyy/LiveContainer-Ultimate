//
//  StikJITHeadless.swift
//  StikJITHeadless
//
//  Upgraded for LiveContainer 3.8.14 Ultimate with StikJIT.xcframework 2.0.1.
//  Runs all synchronous StikJIT operations on a single serial background queue
//  and returns structured, sanitized diagnostics without leaking pairing data.
//

import Foundation
import StikJIT

@available(iOS 17.4, *)
@objc(StikJITWrapper)
public final class StikJITWrapper: NSObject {
    public static let frameworkVersion = "2.0.1"

    /// StikJIT APIs are synchronous and blocking; per StikJIT INTEGRATION.md,
    /// serialize all work on one dedicated background queue.
    private static let serialQueue = DispatchQueue(
        label: "com.kdt.livecontainer.stikjit.serial",
        qos: .userInitiated
    )

    private static func stageName(_ stage: StikJIT.PreparationStage) -> String {
        switch stage {
        case .checkingReachability:
            return "checking_reachability"
        case .checkingDDI:
            return "checking_ddi"
        case .downloadingDDI(let fraction, let status):
            let pct = Int((fraction * 100.0).rounded())
            return "downloading_ddi (\(pct)%: \(status))"
        case .mountingDDI(let fraction):
            let pct = Int((fraction * 100.0).rounded())
            return "mounting_ddi (\(pct)%)"
        case .verifyingDDI:
            return "verifying_ddi"
        case .ready:
            return "ready"
        }
    }

    private static func txmStateString(_ value: Bool?) -> String {
        guard let value else { return "unknown" }
        return value ? "present" : "not_present"
    }

    private static func sanitizeLogLine(_ line: String) -> String {
        var s = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.count > 240 {
            s = String(s.prefix(240)) + "..."
        }
        // Guard against accidental PEM/base64 certificate dumps in third-party logs
        if s.contains("BEGIN CERTIFICATE") || s.contains("BEGIN PRIVATE KEY") || s.contains("HostPrivateKey") {
            return "[redacted sensitive line]"
        }
        return s
    }

    /// Attach-and-detach script for standard JIT apps (no TXM brk loop needed),
    /// matching StikDebug's behavior when no custom script is assigned.
    private static let attachOnlyScriptBase64: String = {
        let js = """
        const pid = get_pid();
        log(`pid = ${pid}`);
        const attachResponse = send_command(`vAttach;${pid.toString(16)}`);
        log(`attach_response = ${attachResponse}`);
        if (!attachResponse || attachResponse.startsWith('E')) {
            try { send_command('D'); } catch (_) {}
            throw new Error(`vAttach failed: ${attachResponse || 'empty response'}`);
        }
        const detachResponse = send_command('D');
        log(`detach_response = ${detachResponse}`);
        """
        return Data(js.utf8).base64EncodedString()
    }()

    private static func postAttachedNotification(for pid: Int32) {
        let name = CFNotificationName("com.kdt.livecontainer.stikjit.attached.\(pid)" as CFString)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), name, nil, nil, true)
    }

    private static func wrapInteractiveScriptSource(_ rawSource: String, hasTXM: Bool) -> StikJIT.Script {
        var body = rawSource
        if body.hasPrefix("\u{FEFF}") {
            body.removeFirst()
        }
        let hasTXMJS = hasTXM ? "true" : "false"
        let shim = """
        if (typeof hasTXM !== 'function') {
            globalThis.hasTXM = function() { return \(hasTXMJS); };
        }
        if (typeof resume_app !== 'function') {
            globalThis.resume_app = function() { return "OK"; };
        }
        if (typeof take_screenshot !== 'function') {
            globalThis.take_screenshot = function() { return ""; };
        }
        (function() {
            const __lcOrigSend = send_command;
            let __lcAttachedNotified = false;
            globalThis.send_command = function(cmd) {
                const res = __lcOrigSend(cmd);
                if (!__lcAttachedNotified && typeof cmd === 'string') {
                    const __trimmedCmd = cmd.trim();
                    if (__trimmedCmd.toLowerCase().indexOf('vattach;') === 0) {
                        if (res && res.indexOf('E') !== 0) {
                            __lcAttachedNotified = true;
                            log('__LC_ATTACHED_OK__');
                        }
                    } else if (__trimmedCmd === 'c') {
                        __lcAttachedNotified = true;
                        log('__LC_ATTACHED_OK__');
                    }
                }
                return res;
            };
        })();

        """
        let combined = shim + body
        return .customBase64(Data(combined.utf8).base64EncodedString())
    }

    private static func resolveScript(_ scriptJs: String?, forceScript: Bool, hasTXM: Bool) -> (script: StikJIT.Script, isInteractive: Bool) {
        let raw = scriptJs?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if raw.isEmpty {
            if forceScript {
                if let src = resolveBundledScriptSource(named: "universal.js") {
                    return (wrapInteractiveScriptSource(src, hasTXM: hasTXM), true)
                }
                return (.universal, true)
            }
            return (.customBase64(attachOnlyScriptBase64), false)
        }
        switch raw.lowercased() {
        case "/frameworks/stikjit.framework/universal.js", "universal.js", "universal":
            if let src = resolveBundledScriptSource(named: "universal.js") {
                return (wrapInteractiveScriptSource(src, hasTXM: hasTXM), true)
            }
            return (.universal, true)
        case "/frameworks/stikjit.framework/legacy.js", "legacy.js", "legacy":
            if let src = resolveBundledScriptSource(named: "legacy.js") {
                return (wrapInteractiveScriptSource(src, hasTXM: hasTXM), true)
            }
            return (.legacy, true)
        case "/geode.js", "geode.js", "geode", "/frameworks/stikdebugapp.framework/geode.js":
            if let src = resolveBundledScriptSource(named: "Geode.js") {
                return (wrapInteractiveScriptSource(src, hasTXM: hasTXM), true)
            }
            return (.universal, true)
        case "/macios.js", "macios.js", "macios", "/frameworks/stikdebugapp.framework/macios.js":
            if let src = resolveBundledScriptSource(named: "maciOS.js") {
                return (wrapInteractiveScriptSource(src, hasTXM: hasTXM), true)
            }
            return (.universal, true)
        default:
            if raw.hasPrefix("/"), FileManager.default.fileExists(atPath: raw),
               let src = try? String(contentsOfFile: raw, encoding: .utf8), !src.isEmpty {
                return (wrapInteractiveScriptSource(src, hasTXM: hasTXM), true)
            }
            if let decodedData = Data(base64Encoded: raw, options: .ignoreUnknownCharacters),
               let src = String(data: decodedData, encoding: .utf8), !src.isEmpty {
                return (wrapInteractiveScriptSource(src, hasTXM: hasTXM), true)
            }
            return (.customBase64(raw), true)
        }
    }

    private static func resolveBundledScriptSource(named fileName: String) -> String? {
        let fm = FileManager.default
        let baseURL = Bundle.main.bundleURL
        let candidates = [
            baseURL.appendingPathComponent(fileName),
            baseURL.appendingPathComponent("../../\(fileName)").standardizedFileURL,
            baseURL.appendingPathComponent("../../Frameworks/StikJIT.framework/\(fileName)").standardizedFileURL,
            baseURL.appendingPathComponent("Frameworks/StikJIT.framework/\(fileName)"),
            baseURL.appendingPathComponent("../../Frameworks/StikDebugApp.framework/\(fileName)").standardizedFileURL,
            baseURL.appendingPathComponent("Frameworks/StikDebugApp.framework/\(fileName)"),
        ]
        for url in candidates where fm.fileExists(atPath: url.path) {
            if let text = try? String(contentsOf: url, encoding: .utf8), !text.isEmpty {
                return text
            }
        }
        return nil
    }

    private static func cachedDDISummary(at paths: DDIPaths) -> [String: Any] {
        let fm = FileManager.default
        let fiveFiles = [
            paths.imagePath,
            paths.trustcachePath,
            paths.manifestPath,
            paths.cryptexInfoPath,
            paths.rootHashPath,
        ]
        let present = fiveFiles.filter { fm.fileExists(atPath: $0) }
        return [
            "cachedCount": present.count,
            "hasPersonalized3": fm.fileExists(atPath: paths.imagePath)
                && fm.fileExists(atPath: paths.trustcachePath)
                && fm.fileExists(atPath: paths.manifestPath),
            "hasCryptex5": present.count == 5,
        ]
    }

    @objc(enableJITWith:timeout:pairingFile:ddiPath:scriptJs:forceScript:)
    public static func enableJIT(
        with pid: Int32,
        timeout: TimeInterval,
        pairingFile: URL,
        ddiPath: URL,
        scriptJs: String?,
        forceScript: Bool
    ) -> NSDictionary {
        return serialQueue.sync {
            let ddiPaths = DDIPaths.default(in: ddiPath)
            let effectiveTimeout = timeout > 0 ? timeout : 5.0
            let config = StikJIT.Configuration(connectionTimeout: effectiveTimeout)

            var lastStage = "init"
            var logs: [String] = []
            var didNotifyAttach = false
            let appendLog: (String) -> Void = { msg in
                let clean = sanitizeLogLine(msg)
                guard !clean.isEmpty else { return }
                if logs.count >= 40 {
                    logs.removeFirst()
                }
                logs.append(clean)
            }

            let trimmedInput = scriptJs?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let wantsInteractive = !trimmedInput.isEmpty || forceScript
            var resolvedTXM: Bool
            if let knownTXM = StikJIT.isTXMPresent {
                resolvedTXM = knownTXM
            } else if wantsInteractive {
                // Resolve real TXM/SPTM presence before wrapping interactive scripts so universal.js / legacy.js
                // never receive a false hasTXM() == false on iOS 26/27 TXM devices in a fresh LiveProcess.
                let readiness = StikJIT.prepareDevice(
                    pairingFile: pairingFile,
                    paths: ddiPaths,
                    configuration: config
                ) { stage in
                    let name = stageName(stage)
                    lastStage = name
                    appendLog("[stage] \(name)")
                }
                switch readiness {
                case .ready(let secState):
                    let osMajor = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
                    resolvedTXM = secState.isTXMPresent ?? StikJIT.isTXMPresent ?? (osMajor >= 26)
                case .unreachable(let reason):
                    appendLog("[error] \(reason)")
                    return [
                        "success": false,
                        "error": reason,
                        "stage": lastStage,
                        "scriptMode": "interactive_script",
                        "txmState": txmStateString(StikJIT.isTXMPresent),
                        "ddiMounted": false,
                        "ddiCache": cachedDDISummary(at: ddiPaths),
                        "version": frameworkVersion,
                        "logs": logs,
                    ]
                case .preparationFailed(let reason):
                    appendLog("[error] \(reason)")
                    return [
                        "success": false,
                        "error": reason,
                        "stage": lastStage,
                        "scriptMode": "interactive_script",
                        "txmState": txmStateString(StikJIT.isTXMPresent),
                        "ddiMounted": false,
                        "ddiCache": cachedDDISummary(at: ddiPaths),
                        "version": frameworkVersion,
                        "logs": logs,
                    ]
                }
            } else {
                let osMajor = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
                resolvedTXM = osMajor >= 26
            }

            let resolved = resolveScript(scriptJs, forceScript: forceScript, hasTXM: resolvedTXM)

            do {
                try StikJIT.enableJIT(
                    targetPID: pid,
                    pairingFile: pairingFile,
                    ddiPaths: ddiPaths,
                    configuration: config,
                    script: resolved.script,
                    forceScript: resolved.isInteractive ? true : false,
                    preparationProgress: { stage in
                        let name = stageName(stage)
                        lastStage = name
                        appendLog("[stage] \(name)")
                    },
                    progress: { line in
                        if resolved.isInteractive && !didNotifyAttach {
                            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                            let lower = trimmed.lowercased()
                            let isAttachSignal = (trimmed == "__LC_ATTACHED_OK__")
                                || (trimmed.hasPrefix("attach_response = ")
                                    && !trimmed.hasPrefix("attach_response = E")
                                    && trimmed != "attach_response =")
                                || lower.contains("attached to pid")
                                || lower.contains("waiting for brk")
                                || lower.contains("waiting for breakpoint")
                            if isAttachSignal {
                                didNotifyAttach = true
                                postAttachedNotification(for: pid)
                                if trimmed == "__LC_ATTACHED_OK__" {
                                    return
                                }
                            }
                        }
                        appendLog(line)
                    }
                )
                return [
                    "success": true,
                    "error": "",
                    "stage": "completed",
                    "scriptMode": resolved.isInteractive ? "interactive_script" : "attach_only",
                    "txmState": txmStateString(StikJIT.isTXMPresent),
                    "ddiMounted": true,
                    "ddiCache": cachedDDISummary(at: ddiPaths),
                    "version": frameworkVersion,
                    "logs": logs,
                ]
            } catch {
                let errDesc = error.localizedDescription
                appendLog("[error] \(errDesc)")
                return [
                    "success": false,
                    "error": errDesc,
                    "stage": lastStage,
                    "scriptMode": resolved.isInteractive ? "interactive_script" : "attach_only",
                    "txmState": txmStateString(StikJIT.isTXMPresent),
                    "ddiMounted": false,
                    "ddiCache": cachedDDISummary(at: ddiPaths),
                    "version": frameworkVersion,
                    "logs": logs,
                ]
            }
        }
    }

    @objc(prepareDeviceWithTimeout:pairingFile:ddiPath:)
    public static func prepareDevice(
        timeout: TimeInterval,
        pairingFile: URL,
        ddiPath: URL
    ) -> NSDictionary {
        return serialQueue.sync {
            let ddiPaths = DDIPaths.default(in: ddiPath)
            let effectiveTimeout = timeout > 0 ? timeout : 5.0
            let config = StikJIT.Configuration(connectionTimeout: effectiveTimeout)

            var lastStage = "init"
            var logs: [String] = []
            let readiness = StikJIT.prepareDevice(
                pairingFile: pairingFile,
                paths: ddiPaths,
                configuration: config
            ) { stage in
                let name = stageName(stage)
                lastStage = name
                if logs.count >= 40 { logs.removeFirst() }
                logs.append("[stage] \(name)")
            }

            switch readiness {
            case .ready(let secState):
                return [
                    "success": true,
                    "readiness": "ready",
                    "reason": "",
                    "stage": "ready",
                    "txmState": txmStateString(secState.isTXMPresent ?? StikJIT.isTXMPresent),
                    "ddiMounted": true,
                    "ddiCache": cachedDDISummary(at: ddiPaths),
                    "version": frameworkVersion,
                    "logs": logs,
                ]
            case .unreachable(let reason):
                return [
                    "success": false,
                    "readiness": "unreachable",
                    "reason": reason,
                    "error": reason,
                    "stage": lastStage,
                    "txmState": txmStateString(StikJIT.isTXMPresent),
                    "ddiMounted": false,
                    "ddiCache": cachedDDISummary(at: ddiPaths),
                    "version": frameworkVersion,
                    "logs": logs,
                ]
            case .preparationFailed(let reason):
                return [
                    "success": false,
                    "readiness": "failed",
                    "reason": reason,
                    "error": reason,
                    "stage": lastStage,
                    "txmState": txmStateString(StikJIT.isTXMPresent),
                    "ddiMounted": false,
                    "ddiCache": cachedDDISummary(at: ddiPaths),
                    "version": frameworkVersion,
                    "logs": logs,
                ]
            }
        }
    }

    @objc(checkDDIStatusWithTimeout:pairingFile:ddiPath:)
    public static func checkDDIStatus(
        timeout: TimeInterval,
        pairingFile: URL,
        ddiPath: URL
    ) -> NSDictionary {
        return serialQueue.sync {
            let ddiPaths = DDIPaths.default(in: ddiPath)
            let effectiveTimeout = timeout > 0 ? timeout : 5.0
            let config = StikJIT.Configuration(connectionTimeout: effectiveTimeout)
            let cache = cachedDDISummary(at: ddiPaths)
            do {
                let mounted = try StikJIT.isDDIMounted(pairingFile: pairingFile, configuration: config)
                return [
                    "success": true,
                    "ddiMounted": mounted,
                    "ddiCache": cache,
                    "txmState": txmStateString(StikJIT.isTXMPresent),
                    "version": frameworkVersion,
                    "error": "",
                ]
            } catch {
                return [
                    "success": false,
                    "ddiMounted": false,
                    "ddiCache": cache,
                    "txmState": txmStateString(StikJIT.isTXMPresent),
                    "version": frameworkVersion,
                    "error": error.localizedDescription,
                ]
            }
        }
    }

    @objc(resetCachedDDIWithDdiPath:)
    public static func resetCachedDDI(ddiPath: URL) -> NSDictionary {
        return serialQueue.sync {
            let ddiPaths = DDIPaths.default(in: ddiPath)
            do {
                try StikJIT.resetCachedDDI(at: ddiPaths)
                let markerURL = URL(fileURLWithPath: ddiPaths.manifestPath)
                    .deletingLastPathComponent()
                    .appendingPathComponent("MountMethod")
                if FileManager.default.fileExists(atPath: markerURL.path) {
                    try? FileManager.default.removeItem(at: markerURL)
                }
                return [
                    "success": true,
                    "error": "",
                    "ddiCache": cachedDDISummary(at: ddiPaths),
                    "version": frameworkVersion,
                ]
            } catch {
                return [
                    "success": false,
                    "error": error.localizedDescription,
                    "ddiCache": cachedDDISummary(at: ddiPaths),
                    "version": frameworkVersion,
                ]
            }
        }
    }

    private final class OnlineDownloadBox: @unchecked Sendable {
        let lock = NSLock()
        var error: Error?
        var logs: [String] = []
        func append(_ line: String) {
            lock.lock()
            defer { lock.unlock() }
            if logs.count >= 40 { logs.removeFirst() }
            logs.append(line)
        }
    }

    @objc(downloadDDIWithDdiPath:forceRedownload:)
    public static func downloadDDI(ddiPath: URL, forceRedownload: Bool) -> NSDictionary {
        return serialQueue.sync {
            let ddiPaths = DDIPaths.default(in: ddiPath)
            let box = OnlineDownloadBox()
            let sem = DispatchSemaphore(value: 0)
            Task.detached(priority: .userInitiated) {
                defer { sem.signal() }
                do {
                    if forceRedownload {
                        try? StikJIT.resetCachedDDI(at: ddiPaths)
                        try await DeveloperDiskImageService.shared.download(to: ddiPaths) { fraction, status in
                            let pct = Int((fraction * 100.0).rounded())
                            box.append("[download] \(pct)%: \(status)")
                        }
                    } else {
                        try await DeveloperDiskImageService.shared.downloadIfNeeded(to: ddiPaths) { fraction, status in
                            let pct = Int((fraction * 100.0).rounded())
                            box.append("[download] \(pct)%: \(status)")
                        }
                    }
                    let osVer = ProcessInfo.processInfo.operatingSystemVersion
                    let usesCryptex = osVer.majorVersion > 26 || (osVer.majorVersion == 26 && osVer.minorVersion >= 4)
                    let markerURL = URL(fileURLWithPath: ddiPaths.manifestPath)
                        .deletingLastPathComponent()
                        .appendingPathComponent("MountMethod")
                    try? (usesCryptex ? "cryptex" : "personalized").write(to: markerURL, atomically: true, encoding: .utf8)
                } catch {
                    box.lock.lock()
                    box.error = error
                    box.lock.unlock()
                    box.append("[error] \(error.localizedDescription)")
                }
            }
            sem.wait()

            box.lock.lock()
            let err = box.error
            let logs = box.logs
            box.lock.unlock()

            if let err {
                return [
                    "success": false,
                    "error": err.localizedDescription,
                    "stage": "downloading_ddi",
                    "ddiCache": cachedDDISummary(at: ddiPaths),
                    "version": frameworkVersion,
                    "logs": logs,
                ]
            }
            return [
                "success": true,
                "error": "",
                "stage": "downloaded_ddi",
                "ddiCache": cachedDDISummary(at: ddiPaths),
                "version": frameworkVersion,
                "logs": logs,
            ]
        }
    }
}
