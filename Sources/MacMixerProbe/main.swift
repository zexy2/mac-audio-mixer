import AudioMixerCore
import AudioMixerEngine
import AppKit
import Darwin
import Foundation

private func isRunningUnderRosetta() -> Bool {
    var translated: Int32 = 0
    var size = MemoryLayout<Int32>.size
    let result = withUnsafeMutablePointer(to: &translated) { pointer in
        sysctlbyname("sysctl.proc_translated", pointer, &size, nil, 0)
    }
    return result == 0 && translated == 1
}

if CommandLine.arguments.contains("--diagnose") {
    let version = ProcessInfo.processInfo.operatingSystemVersion
    let osVersion = "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    #if arch(arm64)
    let architecture = "arm64"
    #elseif arch(x86_64)
    let architecture = "x86_64"
    #else
    let architecture = "unknown"
    #endif

    print("MacMixer diagnostics")
    print("macOS: \(osVersion)")
    print("Architecture: \(architecture)")
    print("Running under Rosetta: \(isRunningUnderRosetta())")
    print("Minimum supported macOS: 14.2")

    if let output = OutputDeviceCatalog().current() {
        let rate = output.sampleRate.map { String(format: "%.0f", $0) } ?? "unknown"
        print("Default output: \(output.name) rate=\(rate)")
    } else {
        print("Default output: none")
    }

    let runningMacMixerPIDs = NSRunningApplication
        .runningApplications(withBundleIdentifier: MacMixerIdentity.bundleID)
        .map { $0.processIdentifier }
    let apps = ProcessGrouping.group(
        AudioProcessCatalog().snapshot(),
        excludedPIDs: Set(runningMacMixerPIDs).union([getpid()]),
        excludedBundleIDs: [MacMixerIdentity.bundleID]
    )
    print("User-facing audio apps: \(apps.count)")
    for app in apps {
        print("- \(app.displayName) [\(app.bundleID)]")
    }
    print("Graph started: false")
    print("System Audio Recording permission: verified only when the live engine starts")
    exit(0)
}

if CommandLine.arguments.contains("--prepare-chrome") {
    let fileManager = FileManager.default
    let source = ChromeProfilePaths.userDataDirectory
    let localState = source.appendingPathComponent("Local State")
    let destinationRoot = ChromeProfilePaths.instancesDirectory

    do {
        let profiles = try ChromeProfileCatalog.activeProfiles(from: localState)
        let plans = profiles.map {
            ChromeInstancePlan(
                profile: $0,
                sourceUserDataDirectory: source,
                destinationRoot: destinationRoot
            )
        }

        print("Active Chrome profiles: \(profiles.count)")
        for plan in plans {
            print("- \(plan.profile.displayName) [\(plan.profile.directoryName)]")
            print("  destination: \(plan.destinationUserDataDirectory.path)")
        }

        guard CommandLine.arguments.contains("--apply") else {
            print("DRY_RUN: no Chrome data was copied")
            print("Close Google Chrome completely, then rerun with --apply --launch")
            exit(0)
        }

        let chromeRunning = NSRunningApplication
            .runningApplications(withBundleIdentifier: "com.google.Chrome")
            .contains { !$0.isTerminated }
        guard !chromeRunning else {
            throw ChromeProfileError.chromeMustBeClosed
        }

        let cloner = ChromeProfileCloner(fileManager: fileManager)
        for plan in plans {
            try cloner.clone(plan)
        }

        print("APPLY_PASS: cloned \(plans.count) Chrome profiles into separate user-data-dir instances")

        if CommandLine.arguments.contains("--launch") {
            guard let chromeApplicationURL = NSWorkspace.shared.urlForApplication(
                withBundleIdentifier: "com.google.Chrome"
            ) else {
                throw ChromeProfileError.chromeApplicationMissing
            }
            for plan in plans {
                let launcher = Process()
                launcher.executableURL = URL(fileURLWithPath: "/usr/bin/open")
                launcher.arguments = ["-na", chromeApplicationURL.path, "--args"] + plan.launchArguments
                try launcher.run()
                launcher.waitUntilExit()
                guard launcher.terminationStatus == 0 else {
                    throw ChromeProfileError.copyFailed("Chrome launch failed for \(plan.profile.displayName)")
                }
            }
            print("LAUNCH_PASS: started isolated Chrome instances")
        }
    } catch {
        print("PREPARE_CHROME_FAIL: \(error.localizedDescription)")
        exit(2)
    }
    exit(0)
}

if CommandLine.arguments.contains("--live-test") {
    print("MacMixer live test")
    print("Chrome audio must already be playing for this test.")

    if #available(macOS 14.2, *) {
        let engine = AudioMixerEngine()
        engine.start(profiles: [:])

        // Activity-based discovery needs one callback window before the first
        // visible app snapshot. Chrome must already be producing audible PCM.
        RunLoop.main.run(until: Date().addingTimeInterval(1.0))

        let initialState = engine.state
        let initialApps = engine.apps
        print("Initial engine state: \(initialState)")
        print("Initial apps: \(initialApps.map { $0.id }.joined(separator: ", "))")

        guard let chrome = initialApps.first(where: { $0.bundleID == "com.google.Chrome" }) else {
            print("LIVE_TEST_FAIL: Google Chrome was not discovered by the running engine")
            engine.stop()
            exit(2)
        }

        print("Chrome target: \(chrome.displayName) processes=\(chrome.processes.count)")
        engine.setProfile(AppProfile(bundleID: chrome.id, volume: 0.5, muted: false))
        print("Chrome gain request: 50%")

        RunLoop.main.run(until: Date().addingTimeInterval(2.0))

        let finalState = engine.state
        let finalApps = engine.apps
        let chromeStillTracked = finalApps.contains { $0.bundleID == "com.google.Chrome" }
        print("After 2s engine state: \(finalState)")
        print("Chrome still tracked: \(chromeStillTracked)")

        let stateIsRunning: Bool
        if case .running = finalState {
            stateIsRunning = true
        } else {
            stateIsRunning = false
        }

        engine.stop()
        print("After stop engine state: \(engine.state)")

        guard stateIsRunning, chromeStillTracked else {
            print("LIVE_TEST_FAIL: engine did not remain healthy while Chrome was targeted")
            exit(3)
        }

        print("LIVE_TEST_PASS: Chrome target discovered, 50% gain applied, graph remained running, teardown completed")
        exit(0)
    } else {
        print("LIVE_TEST_FAIL: macOS 14.2 or newer is required")
        exit(1)
    }
}

let output = OutputDeviceCatalog().current()
let outputRate = output.map { snapshot in
    snapshot.sampleRate.map { String($0) } ?? "unknown"
} ?? "unknown"
print("MacMixer probe")
print("Output: \(output?.name ?? "none") [\(output?.uid ?? "none")] rate=\(outputRate)")

let processes = AudioProcessCatalog().snapshot()
let apps = ProcessGrouping.group(processes)
print("Active audio apps: \(apps.count)")
for app in apps {
    let processIDs = app.processes.map { "\($0.pid)/\($0.processObjectID)" }.joined(separator: ", ")
    print("- \(app.displayName) [\(app.id)] bundle=\(app.bundleID) processes=\(processIDs)")
}

if CommandLine.arguments.contains("--debug") {
    print("Raw Core Audio processes:")
    for process in AudioProcessCatalog().debugSnapshot().sorted(by: { ($0.pid ?? -1) < ($1.pid ?? -1) }) {
        let pid = process.pid.map(String.init) ?? "?"
        let running = process.running.map(String.init) ?? "?"
        let runningOutput = process.runningOutput.map(String.init) ?? "?"
        print(
            "- object=\(process.processObjectID) pid=\(pid) running=\(running) output=\(runningOutput) " +
            "coreBundle=\(process.bundleID ?? "-") appBundle=\(process.applicationBundleID ?? "-") " +
            "name=\(process.applicationName ?? "-")"
        )
    }
}
