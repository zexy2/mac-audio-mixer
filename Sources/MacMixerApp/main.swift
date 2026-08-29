import AudioMixerCore
import AudioMixerEngine
import AppKit
import ServiceManagement
import SwiftUI

@available(macOS 14.2, *)
@main
struct MacMixerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

private final class EventMonitorToken: @unchecked Sendable {
    let value: Any

    init(_ value: Any) {
        self.value = value
    }
}

@available(macOS 14.2, *)
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let store = MixerStore()
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var globalClickMonitor: EventMonitorToken?
    private var localClickMonitor: EventMonitorToken?

    deinit {
        if let globalClickMonitor {
            NSEvent.removeMonitor(globalClickMonitor.value)
        }
        if let localClickMonitor {
            NSEvent.removeMonitor(localClickMonitor.value)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let currentPID = ProcessInfo.processInfo.processIdentifier
    let bundleID = Bundle.main.bundleIdentifier ?? MacMixerIdentity.bundleID
        let anotherInstanceIsRunning = NSRunningApplication
            .runningApplications(withBundleIdentifier: bundleID)
            .contains { $0.processIdentifier != currentPID }

        if anotherInstanceIsRunning {
            // Only one process may own the audio graph and status item.
            NSApplication.shared.terminate(nil)
            return
        }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = "dev.zekiakgul.MacMixer.statusItem"
        item.isVisible = true
        guard let button = item.button else {
            return
        }
        button.image = NSImage(
            systemSymbolName: "speaker.wave.2.fill",
            accessibilityDescription: "MacMixer"
        )
        button.image?.isTemplate = true
        button.toolTip = "MacMixer"
        button.target = self
        button.action = #selector(togglePopover(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem = item

        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.contentViewController = NSHostingController(
            rootView: MixerPopover(store: store)
                .frame(width: 420)
                .padding(16)
        )
        self.popover = popover

        let globalMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            DispatchQueue.main.async {
                self?.closePopoverIfClickWasOutside()
            }
        }
        if let globalMonitor {
            globalClickMonitor = EventMonitorToken(globalMonitor)
        }
        let localMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            DispatchQueue.main.async {
                self?.closePopoverIfClickWasOutside()
            }
            return event
        }
        if let localMonitor {
            localClickMonitor = EventMonitorToken(localMonitor)
        }
    }

    @objc private func togglePopover(_ sender: Any?) {
        guard let button = statusItem?.button, let popover else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            button.highlight(true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    func popoverDidClose(_ notification: Notification) {
        statusItem?.button?.highlight(false)
    }

    private func closePopoverIfClickWasOutside() {
        guard let popover, popover.isShown else { return }

        let mouseLocation = NSEvent.mouseLocation
        let insidePopover = popover.contentViewController?.view.window?.frame.contains(mouseLocation) ?? false
        let insideStatusItem = statusItem?.button?.window?.frame.contains(mouseLocation) ?? false
        guard !insidePopover, !insideStatusItem else { return }

        popover.performClose(nil)
    }
}

@available(macOS 14.2, *)
@MainActor
final class MixerStore: ObservableObject {
    @Published private(set) var apps: [MixerApp] = []
    @Published private(set) var state: EngineState = .stopped
    @Published private(set) var outputName = "No output detected"
    @Published var startsAtLogin = false
    @Published private(set) var chromeSetupStatus: String?
    @Published private(set) var chromeSetupConfirmation: String?

    private let engine = AudioMixerEngine()
    private let uiProcessCatalog = AudioProcessCatalog()
    private let profileStore = ProfileStore()
    @Published private var profiles: [String: AppProfile]
    private var hasStarted = false
    private var chromeSetupPlans: [ChromeInstancePlan] = []
    private var isPreparingChrome = false

    init() {
        profiles = profileStore.load()
        engine.onChange = { [weak self] in
            Task { @MainActor in
                self?.syncFromEngine()
            }
        }
        startsAtLogin = SMAppService.mainApp.status == .enabled
        engine.discover()
        syncFromEngine()
        start()
    }

    func start() {
        hasStarted = true
        engine.start(profiles: profiles)
        if case .failed = engine.state {
            hasStarted = false
        }
        syncFromEngine()
    }

    func stop() {
        hasStarted = false
        engine.stop()
        syncFromEngine()
    }

    func toggleEngine() {
        hasStarted ? stop() : start()
    }

    func restartApp() {
        let appPath = Bundle.main.bundlePath
            .replacingOccurrences(of: "'", with: "'\\''")
        let relauncher = Process()
        relauncher.executableURL = URL(fileURLWithPath: "/bin/sh")
        relauncher.arguments = [
            "-c",
            "sleep 0.8; /usr/bin/open -n -- '\(appPath)'"
        ]

        try? relauncher.run()
        hasStarted = false
        engine.stop()
        NSApplication.shared.terminate(nil)
    }

    func quitApp() {
        hasStarted = false
        engine.stop()
        NSApplication.shared.terminate(nil)
    }

    func refresh() {
        if hasStarted {
            engine.refresh(rebuild: false)
        } else {
            engine.discover()
        }
        syncFromEngine()
    }

    func profile(for app: MixerApp) -> AppProfile {
        if let profile = profiles[app.id] {
            return profile
        }

        // Migrate a legacy bundle-level profile to the concrete app instance.
        // The dictionary key alone is not enough: AudioMixerEngine uses the
        // profile's bundleID when updating the live tap runtime.
        if let legacyProfile = profiles[app.bundleID] {
            return AppProfile(
                bundleID: app.id,
                volume: legacyProfile.volume,
                muted: legacyProfile.muted
            )
        }

        return AppProfile(bundleID: app.id)
    }

    var needsPrivacyAction: Bool {
        switch state {
        case .permissionRequired, .failed:
            return true
        case .stopped, .starting, .running, .degraded:
            return false
        }
    }

    func setVolume(_ volume: Float, for app: MixerApp) {
        var profile = profile(for: app)
        profile.volume = VolumeMath.clamped(volume)
        profiles[app.id] = profile
        engine.setProfile(profile)
        try? profileStore.save(profiles)
    }

    func toggleMute(for app: MixerApp) {
        var profile = profile(for: app)
        profile.muted.toggle()
        profiles[app.id] = profile
        engine.setProfile(profile)
        try? profileStore.save(profiles)
    }

    func resetProfiles() {
        profiles.removeAll()
        profileStore.removeAll()
        for app in apps {
            engine.setProfile(AppProfile(bundleID: app.id))
        }
        syncFromEngine()
    }

    func requestChromeProfileIsolation() {
        guard !isPreparingChrome else { return }
        guard !Self.isChromeRunning else {
            chromeSetupStatus = "Google Chrome'u tamamen kapat, sonra bu butona tekrar bas."
            return
        }

        do {
            let source = Self.chromeUserDataDirectory
            let profiles = try ChromeProfileCatalog.activeProfiles(
                from: source.appendingPathComponent("Local State")
            )
            chromeSetupPlans = profiles.map {
                ChromeInstancePlan(
                    profile: $0,
                    sourceUserDataDirectory: source,
                    destinationRoot: Self.chromeInstancesDirectory
                )
            }
            chromeSetupStatus = nil
            chromeSetupConfirmation = "\(profiles.count) aktif Chrome profili ayrı instance olarak kopyalanacak. Orijinal Chrome verisi değiştirilmeyecek; işlem disk alanı kullanır."
        } catch {
            chromeSetupStatus = error.localizedDescription
        }
    }

    func cancelChromeProfileIsolation() {
        chromeSetupConfirmation = nil
        chromeSetupPlans = []
    }

    func confirmChromeProfileIsolation() {
        guard !chromeSetupPlans.isEmpty, !isPreparingChrome else { return }
        guard let chromeApplicationURL = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: "com.google.Chrome"
        ) else {
            chromeSetupStatus = ChromeProfileError.chromeApplicationMissing.localizedDescription
            return
        }
        let plans = chromeSetupPlans
        chromeSetupConfirmation = nil
        isPreparingChrome = true
        chromeSetupStatus = "Chrome profilleri kopyalanıyor…"

        let work = Task.detached(priority: .userInitiated) { () -> String? in
            do {
                guard !Self.isChromeRunning else {
                    throw ChromeProfileError.chromeMustBeClosed
                }

                let cloner = ChromeProfileCloner()
                for plan in plans {
                    try cloner.clone(plan)
                }
                for plan in plans {
                    try Self.launchChromeInstance(plan, applicationURL: chromeApplicationURL)
                }

                return nil
            } catch {
                return error.localizedDescription
            }
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            if let message = await work.value {
                self.isPreparingChrome = false
                self.chromeSetupStatus = message
            } else {
                self.isPreparingChrome = false
                self.chromeSetupPlans = []
                self.chromeSetupStatus = "\(plans.count) ayrı Chrome instance başlatıldı."
                self.refresh()
            }
        }
    }

    private static var chromeUserDataDirectory: URL {
        ChromeProfilePaths.userDataDirectory
    }

    private static var chromeInstancesDirectory: URL {
        ChromeProfilePaths.instancesDirectory
    }

    nonisolated private static var isChromeRunning: Bool {
        NSRunningApplication
            .runningApplications(withBundleIdentifier: "com.google.Chrome")
            .contains { !$0.isTerminated }
    }

    nonisolated private static func launchChromeInstance(
        _ plan: ChromeInstancePlan,
        applicationURL: URL
    ) throws {
        let launcher = Process()
        launcher.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        launcher.arguments = [
            "-na",
            applicationURL.path,
            "--args"
        ] + plan.launchArguments
        try launcher.run()
        launcher.waitUntilExit()
        guard launcher.terminationStatus == 0 else {
            throw ChromeProfileError.copyFailed("Chrome launch failed for \(plan.profile.displayName)")
        }
    }

    func setLoginItem(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            startsAtLogin = enabled
        } catch {
            startsAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    func openAudioPrivacySettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture",
            "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        ]
        for candidate in candidates {
            if let url = URL(string: candidate), NSWorkspace.shared.open(url) {
                return
            }
        }
    }

    private func syncFromEngine() {
        var visibleApps = Dictionary(
            uniqueKeysWithValues: engine.apps.map { ($0.id, $0) }
        )
        if case .stopped = engine.state {
            let uiDiscoveredApps = ProcessGrouping.group(
                uiProcessCatalog.snapshot(),
                excludedPIDs: [getpid()],
                excludedBundleIDs: [MacMixerIdentity.bundleID]
            )
            for app in uiDiscoveredApps {
                visibleApps[app.id] = visibleApps[app.id] ?? app
            }
        }

        apps = visibleApps.values.sorted {
            $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
        state = engine.state
        outputName = engine.output?.name ?? "No output detected"
    }
}

@available(macOS 14.2, *)
struct MixerPopover: View {
    @ObservedObject var store: MixerStore

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            Divider()

            if store.needsPrivacyAction {
                permissionView
            } else if store.apps.isEmpty {
                emptyState
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .lastTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Active audio apps")
                                .font(.caption.weight(.semibold))
                            Text("Independent volume control")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(store.apps.count)")
                            .font(.caption2.weight(.bold).monospacedDigit())
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.white.opacity(0.10)))
                    }

                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(store.apps) { app in
                                AppVolumeRow(app: app, store: store)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: appListHeight)
                    .layoutPriority(1)
                }
            }

            Divider()
            footer
        }
        .tint(.blue)
        .onAppear {
            store.refresh()
        }
        .contextMenu {
            Button("Restart MacMixer") {
                store.restartApp()
            }
            Divider()
            Button("Quit MacMixer") {
                store.quitApp()
            }
        }
        .alert(
            "Separate Chrome profiles",
            isPresented: Binding(
                get: { store.chromeSetupConfirmation != nil },
                set: { isPresented in
                    if !isPresented { store.cancelChromeProfileIsolation() }
                }
            )
        ) {
            Button("Cancel", role: .cancel) {
                store.cancelChromeProfileIsolation()
            }
            Button("Copy and launch") {
                store.confirmChromeProfileIsolation()
            }
        } message: {
            Text(store.chromeSetupConfirmation ?? "")
        }
    }

    private var appListHeight: CGFloat {
        let desiredHeight = CGFloat(store.apps.count) * 67
        return min(max(desiredHeight, 74), 310)
    }

    private var header: some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.blue.opacity(0.18))
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.blue)
            }
            .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 3) {
                Text("MacMixer")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                Label(store.outputName, systemImage: "speaker.wave.2.fill")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Toggle("", isOn: Binding(
                get: { store.state != .stopped },
                set: { _ in store.toggleEngine() }
            ))
            .labelsHidden()
            .help(store.state == .stopped ? "Start audio engine" : "Stop audio engine")
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(0.07))
                Image(systemName: "waveform.slash")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 48, height: 42)

            Text("No active audio apps")
                .font(.subheadline.weight(.semibold))
            Text("Start audio or a call in Chrome, WhatsApp, or another app.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 104)
        .padding(.horizontal, 18)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(0.045))
        )
    }

    private var permissionView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("System Audio Recording permission required", systemImage: "lock.shield.fill")
                .font(.subheadline.weight(.semibold))
            Text("Allow MacMixer in System Settings, then start the engine again. If access is already allowed, inspect the diagnostic below.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("Open Privacy Settings") {
                store.openAudioPrivacySettings()
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(13)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.orange.opacity(0.10))
        )
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Circle()
                    .fill(statusColor)
                    .frame(width: 7, height: 7)
                Text(statusText)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Reset Profiles") {
                    store.resetProfiles()
                }
                .font(.caption2.weight(.medium))
                .buttonStyle(.link)
            }

            HStack(spacing: 8) {
                Button {
                    store.refresh()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Refresh app list")

                Button {
                    store.restartApp()
                } label: {
                    Label("Restart", systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Restart MacMixer")

                Button {
                    store.quitApp()
                } label: {
                    Label("Quit", systemImage: "power")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Quit MacMixer")
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                store.requestChromeProfileIsolation()
            } label: {
                Label("Separate Chrome profiles", systemImage: "rectangle.3.group")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(store.chromeSetupStatus == "Chrome profilleri kopyalanıyor…")

            if let chromeSetupStatus = store.chromeSetupStatus {
                Text(chromeSetupStatus)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Toggle("Start at login", isOn: Binding(
                get: { store.startsAtLogin },
                set: { store.setLoginItem($0) }
            ))
            .font(.caption)
            .toggleStyle(.checkbox)
        }
    }

    private var statusColor: Color {
        switch store.state {
        case .running: return .green
        case .starting: return .orange
        case .stopped: return .gray
        case .permissionRequired, .degraded, .failed: return .red
        }
    }

    private var statusText: String {
        switch store.state {
        case .running: return "Engine running"
        case .starting: return "Starting audio engine"
        case .stopped: return "Engine stopped"
        case .permissionRequired: return "Permission required"
        case .degraded(let message), .failed(let message): return message
        }
    }
}

@available(macOS 14.2, *)
struct AppVolumeRow: View {
    let app: MixerApp
    @ObservedObject var store: MixerStore

    private var profile: AppProfile { store.profile(for: app) }

    var body: some View {
        HStack(spacing: 10) {
            ApplicationIconView(app: app)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(app.displayName)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                    Spacer()
                    Text("\(Int(profile.volume * 100))%")
                        .monospacedDigit()
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                Slider(value: Binding(
                    get: { profile.volume },
                    set: { store.setVolume($0, for: app) }
                ), in: 0...1)
                .controlSize(.small)
            }

            Button {
                store.toggleMute(for: app)
            } label: {
                Image(systemName: profile.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.borderless)
            .help(profile.muted ? "Unmute" : "Mute")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.white.opacity(0.065))
        )
    }
}

@available(macOS 14.2, *)
struct ApplicationIconView: View {
    let app: MixerApp

    var body: some View {
        Group {
            if let icon = ApplicationIconProvider.icon(for: app) {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            } else {
                Image(systemName: "app.fill")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 30, height: 30)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.white.opacity(0.08))
        )
        .accessibilityLabel("\(app.displayName) icon")
    }
}

@available(macOS 14.2, *)
@MainActor
private enum ApplicationIconProvider {
    private static let cache = NSCache<NSString, NSImage>()

    static func icon(for app: MixerApp) -> NSImage? {
        let cacheKey = app.bundleID as NSString
        if let cached = cache.object(forKey: cacheKey) {
            return cached
        }

        let applicationURL = NSWorkspace.shared
            .urlForApplication(withBundleIdentifier: app.bundleID)
            ?? app.processes
                .compactMap { process in
                    NSRunningApplication(processIdentifier: process.pid)?.bundleURL
                }
                .first

        guard let applicationURL else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: applicationURL.path)
        cache.setObject(icon, forKey: cacheKey)
        return icon
    }
}
