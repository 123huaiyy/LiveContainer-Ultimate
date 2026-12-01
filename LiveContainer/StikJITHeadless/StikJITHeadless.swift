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

    private static func resolveScript(_ scriptJs: String?) -> StikJIT.Script {
        guard let raw = scriptJs?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return .universal
        }
        switch raw {
        case "/Frameworks/StikJIT.framework/universal.js", "universal.js", "universal":
            return .universal
        case "/Frameworks/StikJIT.framework/legacy.js", "legacy.js", "legacy":
            return .legacy
        default:
            if raw.hasPrefix("/"), FileManager.default.fileExists(atPath: raw) {
                return .custom(URL(fileURLWithPath: raw))
            }
            return .customBase64(raw)
        }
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
            let script = resolveScript(scriptJs)
            let effectiveTimeout = timeout > 0 ? timeout : 5.0
            let config = StikJIT.Configuration(connectionTimeout: effectiveTimeout)

            var lastStage = "init"
            var logs: [String] = []
            let appendLog: (String) -> Void = { msg in
                let clean = sanitizeLogLine(msg)
                guard !clean.isEmpty else { return }
                if logs.count >= 40 {
                    logs.removeFirst()
                }
                logs.append(clean)
            }

            do {
                try StikJIT.enableJIT(
                    targetPID: pid,
                    pairingFile: pairingFile,
                    ddiPaths: ddiPaths,
                    configuration: config,
                    script: script,
                    forceScript: forceScript,
                    preparationProgress: { stage in
                        let name = stageName(stage)
                        lastStage = name
                        appendLog("[stage] \(name)")
                    },
                    progress: { line in
                        appendLog(line)
                    }
                )
                return [
                    "success": true,
                    "error": "",
                    "stage": "completed",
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
}
