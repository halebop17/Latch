import SwiftUI
import AppKit
import ReportKit
import ServiceManagement

struct SettingsView: View {

    static let selectedTabKey = "com.latch.settingsSelectedTab"
    static let drivesTabTag   = "drives"
    static let supportTabTag  = "support"
    @AppStorage(SettingsView.selectedTabKey) private var selectedTab = "general"

    // General
    @AppStorage("com.latch.activateOnLaunch")          private var activateOnLaunch          = false
    @AppStorage("com.latch.allowDisplaySleep")         private var allowDisplaySleep          = false
    @AppStorage("com.latch.quitOnTimerExpiry")         private var quitOnTimerExpiry          = false
    @AppStorage("com.latch.notificationsEnabled")      private var notificationsEnabled       = false
    @AppStorage("com.latch.playCrowSound")             private var playCrowSound              = false
    @AppStorage("com.latch.defaultDurationSeconds")    private var defaultDurationSeconds: Double = 0
    @AppStorage("com.latch.menuBarIconStyle")          private var menuBarIconStyle           = MenuBarIconStyle.octopus.rawValue

    // Hotkey
    @AppStorage("com.latch.hotkeyEnabled")             private var hotkeyEnabled              = true
    @AppStorage("com.latch.hotkeyDisplay")             private var hotkeyDisplay              = GlobalHotkeyService.defaultDisplay
    @State private var isRecordingHotkey = false
    @State private var hotkeyMonitor: Any?

    // Battery
    @AppStorage("com.latch.batteryThresholdEnabled")   private var batteryThresholdEnabled    = false
    @AppStorage("com.latch.batteryThreshold")          private var batteryThreshold: Double   = 20

    // Advanced
    @AppStorage("com.latch.deactivateOnLowPowerMode")  private var deactivateOnLowPowerMode   = false
    @AppStorage("com.latch.activateOnExternalDisplay") private var activateOnExternalDisplay  = false
    @AppStorage("com.latch.deactivateOnUserSwitch")    private var deactivateOnUserSwitch     = false
    @AppStorage("com.latch.deactivateOnFocus")         private var deactivateOnFocus          = false
    @ObservedObject private var focusMonitor = AwakeManager.shared.focusMonitor

    @State private var loginItemEnabled = LoginItemManager.isEnabled

    // Drives
    @AppStorage("com.latch.driveKeepAliveEnabled")     private var driveKeepAliveEnabled      = false
    @AppStorage("com.latch.driveKeepAliveIntervalSeconds") private var driveKeepAliveInterval = 30
    @State private var driveVolumeIDs = Set(AppSettings.driveKeepAliveVolumeIDs)
    @State private var externalVolumes: [DriveKeepAliveService.Volume] = []   // filled in onAppear
    @State private var unwritableDriveIDs: Set<String> = []   // chosen drives Latch can't write to
    @State private var apfsContainers: [String: String] = [:] // volume ID → APFS container, for those drives
    @State private var isAddingKeepAwakeVolume = false
    @State private var keepAwakeVolumeError: String?

    struct Tab {
        let id: String
        let title: String
        let symbol: String
    }

    /// Shown as the window's toolbar by SettingsWindowController, in this order.
    static let tabs: [Tab] = [
        Tab(id: "general",     title: "General",    symbol: "gearshape"),
        Tab(id: "battery",     title: "Battery",    symbol: "battery.75"),
        Tab(id: "schedule",    title: "Schedule",   symbol: "calendar.badge.clock"),
        Tab(id: drivesTabTag,  title: "Drives",     symbol: "externaldrive"),
        Tab(id: "advanced",    title: "Advanced",   symbol: "slider.horizontal.3"),
        Tab(id: "log",         title: "Log",        symbol: "clock.badge.checkmark"),
        Tab(id: "urlScheme",   title: "URL Scheme", symbol: "link"),
        Tab(id: supportTabTag, title: "Support",    symbol: "questionmark.bubble"),
        Tab(id: "about",       title: "About",      symbol: "info.circle"),
    ]

    var body: some View {
        Group {
            switch selectedTab {
            case "battery":            batteryTab
            case "schedule":           CrowScheduleView()
            case SettingsView.drivesTabTag: drivesTab
            case "advanced":           advancedTab
            case "log":                SessionLogView()
            case "urlScheme":          urlSchemeTab
            case SettingsView.supportTabTag: SupportSettingsView()   // manual, changelog and the report form (ReportKit)
            case "about":              aboutTab
            default:                   generalTab
            }
        }
        .frame(width: 600, height: 520)
    }

    // MARK: - Tabs

    private var generalTab: some View {
        Form {
            Section("Startup") {
                Toggle("Activate when Latch launches", isOn: $activateOnLaunch)
                Toggle("Start at Login", isOn: $loginItemEnabled)
                    .onChange(of: loginItemEnabled) { newValue in
                        LoginItemManager.setEnabled(newValue)
                    }
            }

            Section("Behavior") {
                Picker("Clicking the icon activates for", selection: $defaultDurationSeconds) {
                    ForEach(ActivationDuration.allCases) { duration in
                        Text(duration.displayName).tag(duration.seconds)
                    }
                }
                Toggle("Allow display to sleep", isOn: $allowDisplaySleep)
                Toggle("Quit when timer expires", isOn: $quitOnTimerExpiry)
                Toggle("Show notifications", isOn: $notificationsEnabled)
                    .onChange(of: notificationsEnabled) { newValue in
                        if newValue { NotificationService.shared.requestAuthorization() }
                    }
                Toggle("Play crow sound when activating", isOn: $playCrowSound)
            }

            Section("Menu Bar Icon") {
                Picker("Style", selection: $menuBarIconStyle) {
                    ForEach(MenuBarIconStyle.allCases) { style in
                        Text(style.displayName).tag(style.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .onChange(of: menuBarIconStyle) { _ in
                    NotificationCenter.default.post(name: MenuBarIconStyle.didChangeNotification, object: nil)
                }
                HStack(spacing: 28) {
                    iconPreview(active: true, label: "Active")
                    iconPreview(active: false, label: "Inactive")
                    Spacer()
                }
                .padding(.vertical, 2)
            }

            Section("Keyboard Shortcut") {
                Toggle("Enable global shortcut", isOn: $hotkeyEnabled)
                    .onChange(of: hotkeyEnabled) { _ in
                        stopHotkeyRecording()
                        GlobalHotkeyService.shared.register()
                    }
                if hotkeyEnabled {
                    LabeledContent("Toggle Latch") {
                        HStack(spacing: 8) {
                            Button(isRecordingHotkey ? "Press keys…" : hotkeyDisplay) {
                                isRecordingHotkey ? stopHotkeyRecording() : startHotkeyRecording()
                            }
                            .font(.system(.body, design: .monospaced))
                            if !isRecordingHotkey && hotkeyDisplay != GlobalHotkeyService.defaultDisplay {
                                Button("Reset") { resetHotkey() }
                            }
                        }
                    }
                }
            }

            Section {
                Button("Quit Latch") { NSApp.terminate(nil) }
                    .foregroundStyle(.red)
            }
        }
        .formStyle(.grouped)
        .onDisappear { stopHotkeyRecording() }
    }

    private func iconPreview(active: Bool, label: String) -> some View {
        let style = MenuBarIconStyle(rawValue: menuBarIconStyle) ?? .octopus
        let assetName = active ? style.activeAssetName : style.inactiveAssetName
        return HStack(spacing: 6) {
            if let image = NSImage(named: assetName) {
                Image(nsImage: image)
                    .renderingMode(.template)
                    .foregroundStyle(.primary)
            }
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Hotkey recording

    private func startHotkeyRecording() {
        guard !isRecordingHotkey else { return }
        isRecordingHotkey = true
        // Release the current combo so pressing it while recording doesn't toggle Latch.
        GlobalHotkeyService.shared.unregisterHotkey()
        hotkeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {  // Escape cancels
                stopHotkeyRecording()
                return nil
            }
            if let combo = GlobalHotkeyService.capture(event) {
                AppSettings.hotkeyKeyCode = combo.keyCode
                AppSettings.hotkeyModifiers = combo.modifiers
                hotkeyDisplay = combo.display
                stopHotkeyRecording()
                return nil
            }
            return nil  // swallow keystrokes while recording
        }
    }

    private func stopHotkeyRecording() {
        if let monitor = hotkeyMonitor {
            NSEvent.removeMonitor(monitor)
            hotkeyMonitor = nil
        }
        isRecordingHotkey = false
        GlobalHotkeyService.shared.register()
    }

    private func resetHotkey() {
        AppSettings.hotkeyKeyCode = nil
        AppSettings.hotkeyModifiers = nil
        hotkeyDisplay = GlobalHotkeyService.defaultDisplay
        GlobalHotkeyService.shared.register()
    }

    private var batteryTab: some View {
        Form {
            Section {
                Toggle("Auto-deactivate below battery level", isOn: $batteryThresholdEnabled)
                if batteryThresholdEnabled {
                    HStack {
                        Slider(value: $batteryThreshold, in: 5...50, step: 5)
                        Text("\(Int(batteryThreshold))%")
                            .monospacedDigit()
                            .frame(width: 40, alignment: .trailing)
                    }
                }
            } footer: {
                Text("Latch will deactivate when your battery drops to or below this level.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var drivesTab: some View {
        Form {
            Section {
                Toggle("Keep chosen drives awake while Latch is active", isOn: Binding(
                    get: { driveKeepAliveEnabled },
                    set: { AwakeManager.shared.setDriveKeepAlive(enabled: $0) }
                ))
                Picker("Write every", selection: $driveKeepAliveInterval) {
                    Text("30 sec").tag(30)
                    ForEach(1...5, id: \.self) { m in
                        Text("\(m) min").tag(m * 60)
                    }
                }
                .onChange(of: driveKeepAliveInterval) { _ in
                    AwakeManager.shared.refreshDriveKeepAlive()
                }
            } footer: {
                Text("macOS spins external hard drives down after about a minute without use, which makes Finder and Open/Save dialogs stall while they wake. Latch briefly writes and deletes a tiny hidden file on each chosen drive to keep it spinning. You can also toggle this from the menu bar.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                if externalVolumes.isEmpty {
                    Text("No external drives connected.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(externalVolumes) { volume in
                        Toggle(volume.name, isOn: Binding(
                            get: { driveVolumeIDs.contains(volume.id) },
                            set: { on in
                                if on { driveVolumeIDs.insert(volume.id) } else { driveVolumeIDs.remove(volume.id) }
                                AppSettings.driveKeepAliveVolumeIDs = Array(driveVolumeIDs)
                                AwakeManager.shared.refreshDriveKeepAlive()
                                checkChosenDrives()
                            }
                        ))
                        if driveVolumeIDs.contains(volume.id) && unwritableDriveIDs.contains(volume.id) {
                            unwritableDriveWarning(for: volume)
                        }
                    }
                }
                // Chosen drives that aren't plugged in can't be unticked above — offer to forget them.
                let missing = driveVolumeIDs.subtracting(externalVolumes.map(\.id))
                if !missing.isEmpty {
                    HStack {
                        Text("\(missing.count) chosen drive\(missing.count == 1 ? "" : "s") not connected")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Forget") {
                            driveVolumeIDs.subtract(missing)
                            AppSettings.driveKeepAliveVolumeIDs = Array(driveVolumeIDs)
                            AwakeManager.shared.refreshDriveKeepAlive()
                        }
                        .controlSize(.small)
                    }
                }
            } header: {
                HStack {
                    Text("Drives")
                    Spacer()
                    Button("Show Log") { NSWorkspace.shared.open(DriveKeepAliveService.logURL) }
                        .controlSize(.small)
                    Button("Refresh") {
                        externalVolumes = DriveKeepAliveService.externalVolumes()
                        checkChosenDrives()
                    }
                    .controlSize(.small)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            externalVolumes = DriveKeepAliveService.externalVolumes()
            driveVolumeIDs = Set(AppSettings.driveKeepAliveVolumeIDs)
            checkChosenDrives()
        }
    }

    @ViewBuilder
    private func unwritableDriveWarning(for volume: DriveKeepAliveService.Volume) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Latch can't write to this drive, so it can't keep it awake.",
                  systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
            if let container = apfsContainers[volume.id] {
                Text("Latch can add a small “Keep Awake” volume to the same disk and keep that awake instead. It shares the disk's free space and doesn't touch anything on \(volume.name).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button(isAddingKeepAwakeVolume ? "Adding…" : "Add “Keep Awake” Volume") {
                    addKeepAwakeVolume(replacing: volume, container: container)
                }
                .controlSize(.small)
                .disabled(isAddingKeepAwakeVolume)
                if let keepAwakeVolumeError {
                    Text(keepAwakeVolumeError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            } else {
                Text("Select the drive in Finder, choose File → Get Info, and tick “Ignore ownership on this volume”.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Finds chosen drives Latch can't write to.  Off the main thread: it touches the drives.
    private func checkChosenDrives() {
        let chosen = externalVolumes.filter { driveVolumeIDs.contains($0.id) }
        DispatchQueue.global(qos: .userInitiated).async {
            let unwritable = chosen.filter { !DriveKeepAliveService.canKeepAwake($0) }
            let containers = unwritable.compactMap { volume in
                DriveKeepAliveService.apfsContainer(of: volume).map { (volume.id, $0) }
            }
            DispatchQueue.main.async {
                unwritableDriveIDs = Set(unwritable.map(\.id))
                apfsContainers = Dictionary(uniqueKeysWithValues: containers)
            }
        }
    }

    /// Adds a "Keep Awake" volume next to `volume` and keeps that awake in its place.
    private func addKeepAwakeVolume(replacing volume: DriveKeepAliveService.Volume, container: String) {
        isAddingKeepAwakeVolume = true
        keepAwakeVolumeError = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try DriveKeepAliveService.addKeepAwakeVolume(to: container) }
            DispatchQueue.main.async {
                isAddingKeepAwakeVolume = false
                switch result {
                case .success(let newID):
                    driveVolumeIDs.remove(volume.id)
                    driveVolumeIDs.insert(newID)
                    AppSettings.driveKeepAliveVolumeIDs = Array(driveVolumeIDs)
                    AwakeManager.shared.refreshDriveKeepAlive()
                    externalVolumes = DriveKeepAliveService.externalVolumes()
                    checkChosenDrives()
                case .failure(let error):
                    keepAwakeVolumeError = error.localizedDescription
                }
            }
        }
    }

    private var advancedTab: some View {
        Form {
            Section("Power") {
                Toggle("Deactivate when Low Power Mode is on", isOn: $deactivateOnLowPowerMode)
            }

            Section("Focus") {
                Toggle("Deactivate when a Focus mode is on", isOn: $deactivateOnFocus)
                    .onChange(of: deactivateOnFocus) { newValue in
                        if newValue { focusMonitor.probeAvailability() }
                    }
                if deactivateOnFocus && !focusMonitor.isAvailable {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Latch can't see your Focus state yet. Grant it Full Disk Access under System Settings → Privacy & Security, then relaunch Latch.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button("Open Privacy Settings") {
                            let url = "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
                            if let url = URL(string: url) { NSWorkspace.shared.open(url) }
                        }
                        .controlSize(.small)
                    }
                }
            }

            Section("Display") {
                Toggle("Activate when an external display is connected", isOn: $activateOnExternalDisplay)
            }

            Section("User Accounts") {
                Toggle("Deactivate while another user account is active", isOn: $deactivateOnUserSwitch)
            }
        }
        .formStyle(.grouped)
        .onAppear { focusMonitor.probeAvailability() }
    }

    private var urlSchemeTab: some View {
        Form {
            Section("Control Latch from Terminal or Apple Shortcuts") {
                urlRow(label: "Activate indefinitely",  value: "latch:///activate")
                urlRow(label: "Activate for 30 min",    value: "latch:///activate?minutes=30")
                urlRow(label: "Activate for 2 hours",   value: "latch:///activate?hours=2")
                urlRow(label: "Deactivate",              value: "latch:///deactivate")
                urlRow(label: "Toggle",                  value: "latch:///toggle")
            }

            Section("Example (Terminal)") {
                urlRow(label: "Open URL", value: "open \"latch:///activate?minutes=30\"")
            }
        }
        .formStyle(.grouped)
    }

    private var aboutTab: some View {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? ""
        let build = info?["CFBundleVersion"] as? String ?? ""
        return Form {
            Section {
                VStack(spacing: 4) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 96, height: 96)
                    Text("Latch")
                        .font(.title.bold())
                    Text("Version \(version) (Build \(build))")
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }

            Section {
                LabeledContent("Website") {
                    Link("monokern.app/latch", destination: URL(string: "https://monokern.app/latch")!)
                }
                LabeledContent("Check out more apps by Monokern") {
                    Link("monokern.app", destination: URL(string: "https://monokern.app")!)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func urlRow(label: String, value: String) -> some View {
        LabeledContent(label) {
            Text(value)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
    }
}

