@preconcurrency import AppKit
import Foundation

@MainActor
final class BatteryStatusBarController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private let cli = BatteryCLI()
    private let userDefaults = UserDefaults.standard
    private let forceDischargeDefaultsKey = "force_discharge_if_needed"
    private let percentagePresets = ["60", "70", "80", "85", "90"]
    private let rangePresets = ["50-60", "60-70", "70-80", "75-80", "80-90"]

    private lazy var powerSourceMonitor = PowerSourceMonitor { [weak self] in
        self?.powerSourceDidChange()
    }

    private var refreshTimer: Timer?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var latestStatus: BatteryStatus?
    private var latestLimiterState = false
    private var latestSavedSetting: MaintenanceSetting?
    private var latestPowerSource: PowerSourceKind = PowerSourceState.currentKind()
    private var appVersion = "dev"

    func start() {
        configureStatusItem()

        Task {
            await boot()
        }
    }

    private func configureStatusItem() {
        guard let button = statusItem.button else {
            return
        }

        menu.delegate = self
        button.image = iconImage(for: 100, active: false)
        button.imagePosition = .imageOnly
        button.target = self
        button.action = #selector(showMenu)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    private func boot() async {
        BatteryLogger.log("\n===\n=== Starting Swift tray app\n===\n")
        statusItem.button?.title = " updating..."

        do {
            appVersion = (try? await cli.bundledCLIVersion()) ?? "dev"
            try await initializeLocalInstallation()
            latestPowerSource = PowerSourceState.currentKind()
            try await refreshMenu()
            registerWorkspaceObservers()
            powerSourceMonitor.start()
            BatteryLogger.log("Swift tray app boot complete")
        } catch {
            showAlert(
                message: "Battery limiter initialization error",
                informativeText: error.localizedDescription
            )
            NSApp.terminate(nil)
        }
    }

    private func initializeLocalInstallation() async throws {
        switch await cli.installationStatus() {
        case .current:
            BatteryLogger.log("Battery CLI installation is current")
        case .missing:
            let confirmed = confirm(
                message: "Welcome to Battery.",
                informativeText: """
                The app needs to install the bundled local CLI components, so macOS will ask for your password.

                This build does not use network downloads or telemetry.
                """
            )

            guard confirmed else {
                throw CocoaError(.userCancelled)
            }

            try await cli.installBundledCLI()
            showAlert(
                message: "Battery components installed",
                informativeText: "The bundled local CLI was installed successfully."
            )
        case let .outdated(installedVersion, bundledVersion):
            let shouldUpdate = confirm(
                message: "A local Battery CLI update is available.",
                informativeText: """
                Installed: \(installedVersion ?? "unknown")
                Bundled: \(bundledVersion ?? "unknown")

                Updating uses the app's bundled local files only.
                """
            )

            guard shouldUpdate else {
                BatteryLogger.log("Skipping bundled local update at user request")
                return
            }

            try await cli.installBundledCLI()
        }
    }

    @objc private func showMenu() {
        Task {
            do {
                try await refreshMenu()
            } catch {
                showAlert(
                    message: "Battery menu refresh failed",
                    informativeText: error.localizedDescription
                )
            }

            statusItem.menu = menu
            statusItem.button?.performClick(nil)
        }
    }

    func menuDidClose(_ menu: NSMenu) {
        statusItem.menu = nil
    }

    private func refreshMenu() async throws {
        let status = try await cli.fetchStatus()
        let limiterEnabled = try await cli.isLimiterEnabled()
        let savedSetting = await cli.savedMaintenanceSetting()
        let powerSource = PowerSourceState.currentKind()

        latestStatus = status
        latestLimiterState = limiterEnabled
        latestSavedSetting = savedSetting
        latestPowerSource = powerSource

        statusItem.button?.title = ""
        statusItem.button?.image = iconImage(for: status.percentage, active: limiterEnabled)

        rebuildMenu(
            status: status,
            limiterEnabled: limiterEnabled,
            savedSetting: savedSetting,
            powerSource: powerSource
        )
        scheduleRefresh(for: status)
    }

    private func rebuildMenu(
        status: BatteryStatus,
        limiterEnabled: Bool,
        savedSetting: MaintenanceSetting?,
        powerSource: PowerSourceKind
    ) {
        menu.removeAllItems()

        addDisabledItem("Battery: \(status.batteryState)")
        addDisabledItem("Power Source: \(powerSource.displayName)")
        addDisabledItem("Limiter: \(LimiterPresentation.stateDescription(savedSetting: savedSetting, limiterEnabled: limiterEnabled))")
        addDisabledItem("Power Control: \(status.daemonState)")
        menu.addItem(.separator())

        let primaryActionTitle = LimiterPresentation.primaryActionTitle(
            savedSetting: savedSetting,
            limiterEnabled: limiterEnabled
        )
        let primaryActionItem = NSMenuItem(
            title: primaryActionTitle,
            action: #selector(toggleLimiterAction),
            keyEquivalent: ""
        )
        primaryActionItem.target = self
        menu.addItem(primaryActionItem)

        let setLimitItem = NSMenuItem(title: "Set Battery Limit", action: nil, keyEquivalent: "")
        menu.setSubmenu(makeSetLimitSubmenu(savedSetting: savedSetting), for: setLimitItem)
        menu.addItem(setLimitItem)

        let advancedItem = NSMenuItem(title: "Advanced Settings", action: nil, keyEquivalent: "")
        menu.setSubmenu(makeAdvancedSubmenu(), for: advancedItem)
        menu.addItem(advancedItem)

        menu.addItem(.separator())

        let aboutMenu = NSMenu()
        let networkNoteItem = NSMenuItem(
            title: "Network access is disabled in this build",
            action: nil,
            keyEquivalent: ""
        )
        networkNoteItem.isEnabled = false
        aboutMenu.addItem(networkNoteItem)

        let uninstallItem = NSMenuItem(
            title: "Uninstall Battery \(appVersion)",
            action: #selector(uninstallAction),
            keyEquivalent: ""
        )
        uninstallItem.target = self
        aboutMenu.addItem(uninstallItem)

        let aboutItem = NSMenuItem(title: "About \(appVersion)", action: nil, keyEquivalent: "")
        menu.setSubmenu(aboutMenu, for: aboutItem)
        menu.addItem(aboutItem)

        let quitItem = NSMenuItem(title: "Quit", action: #selector(quitAction), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    private func makeSetLimitSubmenu(savedSetting: MaintenanceSetting?) -> NSMenu {
        let submenu = NSMenu()

        for preset in percentagePresets {
            let setting = MaintenanceSetting.percentage(preset)
            submenu.addItem(makePresetMenuItem(setting: setting, savedSetting: savedSetting))
        }

        submenu.addItem(.separator())

        for preset in rangePresets {
            let setting = MaintenanceSetting.percentage(preset)
            submenu.addItem(makePresetMenuItem(setting: setting, savedSetting: savedSetting))
        }

        submenu.addItem(.separator())

        let customItem = NSMenuItem(
            title: "Custom Target or Range…",
            action: #selector(setCustomTargetAction),
            keyEquivalent: ""
        )
        customItem.target = self
        submenu.addItem(customItem)

        return submenu
    }

    private func makeAdvancedSubmenu() -> NSMenu {
        let submenu = NSMenu()

        let forceDischargeItem = NSMenuItem(
            title: "Allow force-discharging",
            action: #selector(toggleForceDischargeAction),
            keyEquivalent: ""
        )
        forceDischargeItem.target = self
        forceDischargeItem.state = forceDischargeAllowed ? .on : .off
        submenu.addItem(forceDischargeItem)

        let customVoltageItem = NSMenuItem(
            title: "Custom Voltage Target…",
            action: #selector(setCustomVoltageTargetAction),
            keyEquivalent: ""
        )
        customVoltageItem.target = self
        submenu.addItem(customVoltageItem)

        return submenu
    }

    private func makePresetMenuItem(
        setting: MaintenanceSetting,
        savedSetting: MaintenanceSetting?
    ) -> NSMenuItem {
        let item = NSMenuItem(
            title: setting.menuLabelTarget,
            action: #selector(applyPresetSettingAction(_:)),
            keyEquivalent: ""
        )
        item.target = self
        item.representedObject = setting.rawInputString as NSString
        item.state = savedSetting?.selectionIdentifier == setting.selectionIdentifier ? .on : .off
        return item
    }

    @objc private func toggleLimiterAction() {
        Task {
            do {
                if latestLimiterState {
                    let percentage = try await cli.pauseMaintenance()
                    statusItem.button?.image = iconImage(for: percentage, active: false)
                } else {
                    let percentage = try await cli.resumeMaintenance(forceDischargeAllowed: forceDischargeAllowed)
                    statusItem.button?.image = iconImage(for: percentage, active: true)
                }
                try await refreshMenu()
            } catch {
                showAlert(
                    message: "Unable to update the battery limiter",
                    informativeText: error.localizedDescription
                )
            }
        }
    }

    @objc private func applyPresetSettingAction(_ sender: NSMenuItem) {
        guard let rawInput = sender.representedObject as? String else {
            return
        }

        applyMaintenanceInput(rawInput)
    }

    @objc private func setCustomTargetAction() {
        let initialValue = latestSavedSetting?.rawInputString ?? "80"
        guard let input = promptForTextInput(
            message: "Set a battery maintenance target",
            informativeText: "Examples: 80, 70-80, 11.4V ±0.3V",
            defaultValue: initialValue
        ) else {
            return
        }

        applyMaintenanceInput(input)
    }

    @objc private func setCustomVoltageTargetAction() {
        let initialValue = latestSavedSetting?.rawInputString ?? "11.4V ±0.3V"
        guard let input = promptForTextInput(
            message: "Set a voltage maintenance target",
            informativeText: "Examples: 11.4V ±0.3V or 11.4 0.3",
            defaultValue: initialValue
        ) else {
            return
        }

        applyMaintenanceInput(input)
    }

    private func applyMaintenanceInput(_ input: String) {
        Task {
            do {
                let setting = try MaintenanceSettingUserInputParser.parse(input)
                let percentage = try await cli.applyMaintenanceSetting(
                    setting,
                    forceDischargeAllowed: forceDischargeAllowed
                )
                statusItem.button?.image = iconImage(for: percentage, active: true)
                try await refreshMenu()
            } catch {
                showAlert(
                    message: "Unable to apply the battery target",
                    informativeText: error.localizedDescription
                )
            }
        }
    }

    @objc private func toggleForceDischargeAction() {
        if !forceDischargeAllowed {
            let proceed = confirm(
                message: "Allow force-discharging?",
                informativeText: """
                This lets the battery drain to the desired maintenance level while plugged in.

                It does not work well in clamshell mode.
                """
            )

            guard proceed else {
                return
            }
        }

        userDefaults.set(!forceDischargeAllowed, forKey: forceDischargeDefaultsKey)

        if latestLimiterState {
            Task {
                do {
                    _ = try await cli.reapplyCurrentMaintenanceSetting(
                        forceDischargeAllowed: forceDischargeAllowed
                    )
                    try await refreshMenu()
                } catch {
                    showAlert(
                        message: "Unable to update the force-discharge setting",
                        informativeText: error.localizedDescription
                    )
                }
            }
            return
        }

        Task {
            try? await refreshMenu()
        }
    }

    @objc private func uninstallAction() {
        let confirmed = confirm(
            message: "Are you sure you want to uninstall Battery?",
            informativeText: "This restores the saved original SMC state when available and removes the installed local CLI files."
        )

        guard confirmed else {
            return
        }

        Task {
            do {
                try await cli.uninstallInstalledCLI()
                showAlert(message: "Battery is now uninstalled.", informativeText: nil)
                NSApp.terminate(nil)
            } catch {
                showAlert(message: "Unable to uninstall Battery", informativeText: error.localizedDescription)
            }
        }
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }

    private var forceDischargeAllowed: Bool {
        userDefaults.bool(forKey: forceDischargeDefaultsKey)
    }

    private func scheduleRefresh(for status: BatteryStatus) {
        refreshTimer?.invalidate()

        let interval = RefreshIntervalPolicy.interval(
            for: status,
            onBatteryPower: PowerSourceState.isOnBatteryPower
        )

        refreshTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self else {
                    return
                }

                do {
                    try await self.refreshMenu()
                } catch {
                    BatteryLogger.log("Timer refresh failed:", error.localizedDescription)
                }
            }
        }
    }

    private func registerWorkspaceObservers() {
        let center = NSWorkspace.shared.notificationCenter

        let wakeObserver = center.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else {
                    return
                }
                try? await self.refreshMenu()
            }
        }

        let sleepObserver = center.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshTimer?.invalidate()
            }
        }

        let activeObserver = center.addObserver(
            forName: NSWorkspace.sessionDidBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else {
                    return
                }
                try? await self.refreshMenu()
            }
        }

        let inactiveObserver = center.addObserver(
            forName: NSWorkspace.sessionDidResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshTimer?.invalidate()
            }
        }

        workspaceObservers = [wakeObserver, sleepObserver, activeObserver, inactiveObserver]
    }

    private func powerSourceDidChange() {
        let currentPowerSource = PowerSourceState.currentKind()
        let shouldReapply = PowerSourceReactionPolicy.shouldReapplyLimiter(
            previous: latestPowerSource,
            current: currentPowerSource,
            limiterEnabled: latestLimiterState
        )
        latestPowerSource = currentPowerSource

        Task {
            do {
                if shouldReapply {
                    BatteryLogger.log("Power source changed to \(currentPowerSource.displayName), reapplying limiter")
                    _ = try await cli.reapplyCurrentMaintenanceSetting(
                        forceDischargeAllowed: forceDischargeAllowed
                    )
                }
                try await refreshMenu()
            } catch {
                BatteryLogger.log("Power source refresh failed:", error.localizedDescription)
            }
        }
    }

    private func iconImage(for percentage: Int, active: Bool) -> NSImage? {
        let assetName = BatteryIconAssetName.make(percentage: percentage, active: active)
        guard let imageURL = try? AppResourceLocator().assetURL(named: assetName) else {
            return nil
        }

        let image = NSImage(contentsOf: imageURL)
        image?.isTemplate = true
        return image
    }

    private func addDisabledItem(_ title: String) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        menu.addItem(item)
    }

    private func showAlert(message: String, informativeText: String?) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = informativeText ?? ""
        alert.alertStyle = .informational
        alert.runModal()
    }

    private func confirm(message: String, informativeText: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = informativeText
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Confirm")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func promptForTextInput(
        message: String,
        informativeText: String,
        defaultValue: String
    ) -> String? {
        let textField = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        textField.stringValue = defaultValue
        textField.placeholderString = defaultValue

        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = informativeText
        alert.alertStyle = .informational
        alert.accessoryView = textField
        alert.addButton(withTitle: "Apply")
        alert.addButton(withTitle: "Cancel")

        let response = alert.runModal()
        guard response == .alertFirstButtonReturn else {
            return nil
        }

        let value = textField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}
