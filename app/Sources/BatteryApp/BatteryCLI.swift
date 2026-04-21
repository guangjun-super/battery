import Foundation

enum InstallationStatus: Equatable {
    case current
    case missing
    case outdated(installedVersion: String?, bundledVersion: String?)
}

enum BatteryCLIError: LocalizedError {
    case unsupportedDevice

    var errorDescription: String? {
        switch self {
        case .unsupportedDevice:
            return "This device has no internal battery. Battery currently supports Apple Silicon MacBooks."
        }
    }
}

actor BatteryCLI {
    private let shell: ShellCommandRunner
    private let resources: AppResourceLocator
    private let fileManager: FileManager

    private let installedDirectoryURL = URL(
        fileURLWithPath: "/usr/local/co.palokaj.battery",
        isDirectory: true
    )

    private var installedBatteryURL: URL {
        installedDirectoryURL.appendingPathComponent("battery")
    }

    private var installedSmcURL: URL {
        installedDirectoryURL.appendingPathComponent("smc")
    }

    private var configDirectoryURL: URL {
        fileManager.homeDirectoryForCurrentUser.appendingPathComponent(".battery", isDirectory: true)
    }

    private var maintainPercentageTrackerURL: URL {
        configDirectoryURL.appendingPathComponent("maintain.percentage")
    }

    private var maintainVoltageTrackerURL: URL {
        configDirectoryURL.appendingPathComponent("maintain.voltage")
    }

    init(
        shell: ShellCommandRunner = ShellCommandRunner(),
        resources: AppResourceLocator = AppResourceLocator(),
        fileManager: FileManager = .default
    ) {
        self.shell = shell
        self.resources = resources
        self.fileManager = fileManager
    }

    func installationStatus() async -> InstallationStatus {
        let securelyInstalled = await isInstalledSecurely()
        if !securelyInstalled {
            return .missing
        }

        let bundledVersion = try? bundledCLIVersion()
        let installedVersion = try? await installedCLIVersion()
        if bundledVersion != nil, bundledVersion != installedVersion {
            return .outdated(installedVersion: installedVersion, bundledVersion: bundledVersion)
        }

        return .current
    }

    func bundledCLIVersion() throws -> String? {
        let scriptContents = try String(
            contentsOf: resources.bundledBatteryScriptURL(),
            encoding: .utf8
        )

        let pattern = /BATTERY_CLI_VERSION="([^"]+)"/
        guard let match = scriptContents.firstMatch(of: pattern) else {
            return nil
        }

        return String(match.output.1)
    }

    func installedCLIVersion() async throws -> String? {
        guard await isInstalledSecurely() else {
            return nil
        }

        let result = try await runInstalled(arguments: ["version"])
        let version = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return version.isEmpty ? nil : version
    }

    func installBundledCLI() async throws {
        let setupScript = try resources.setupScriptURL()
        let command = "/bin/bash \(ShellQuoter.sh(setupScript.path)) \(ShellQuoter.sh(NSUserName()))"
        let script = "do shell script \(ShellQuoter.appleScriptLiteral(command)) with administrator privileges"
        _ = try await shell.runAppleScript(script)
    }

    func uninstallInstalledCLI() async throws {
        let command = "sudo \(ShellQuoter.sh(installedBatteryURL.path)) uninstall silent"
        let script = "do shell script \(ShellQuoter.appleScriptLiteral(command)) with administrator privileges"
        _ = try await shell.runAppleScript(script)
    }

    func fetchStatus() async throws -> BatteryStatus {
        let powerSnapshot = try await shell.run("/usr/bin/pmset", arguments: ["-g", "batt"])
        if !powerSnapshot.stdout.contains("%") {
            throw BatteryCLIError.unsupportedDevice
        }

        let result = try await runInstalled(arguments: ["status_csv"])
        return try BatteryStatusParser.parse(csvLine: result.stdout)
    }

    func isLimiterEnabled() async throws -> Bool {
        let result = try await runInstalled(arguments: ["status"])
        return result.stdout.contains("being maintained at")
    }

    func enableLimiter(forceDischargeAllowed: Bool) async throws -> Int {
        try await applyMaintenanceSetting(currentMaintenanceSetting(), forceDischargeAllowed: forceDischargeAllowed)
    }

    func applyMaintenanceSetting(
        _ setting: MaintenanceSetting,
        forceDischargeAllowed: Bool
    ) async throws -> Int {
        let arguments = ["maintain"] + setting.commandArguments(forceDischargeAllowed: forceDischargeAllowed)
        _ = try await runInstalled(arguments: arguments)
        return try await fetchStatus().percentage
    }

    func disableLimiter() async throws -> Int {
        _ = try await runInstalled(arguments: ["maintain", "stop"])
        return try await fetchStatus().percentage
    }

    func pauseMaintenance() async throws -> Int {
        try await disableLimiter()
    }

    func resumeMaintenance(forceDischargeAllowed: Bool) async throws -> Int {
        try await applyMaintenanceSetting(currentMaintenanceSetting(), forceDischargeAllowed: forceDischargeAllowed)
    }

    func reapplyCurrentMaintenanceSetting(forceDischargeAllowed: Bool) async throws -> Int {
        try await applyMaintenanceSetting(currentMaintenanceSetting(), forceDischargeAllowed: forceDischargeAllowed)
    }

    func savedMaintenanceSetting() -> MaintenanceSetting? {
        let percentageLine = readTrackerLine(at: maintainPercentageTrackerURL)
        let voltageLine = readTrackerLine(at: maintainVoltageTrackerURL)
        return try? MaintenanceSettingParser.parse(
            percentageTrackerLine: percentageLine,
            voltageTrackerLine: voltageLine
        )
    }

    func currentMaintenanceSetting() -> MaintenanceSetting {
        savedMaintenanceSetting() ?? .defaultPercentage
    }

    private func readTrackerLine(at url: URL) -> String? {
        guard let line = try? String(contentsOf: url, encoding: .utf8) else {
            return nil
        }

        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func runInstalled(arguments: [String]) async throws -> ShellOutput {
        try await shell.run(installedBatteryURL.path, arguments: arguments)
    }

    private func isInstalledSecurely() async -> Bool {
        let hasDirectory = await checkRootOwnedNonSymlink(at: installedDirectoryURL)
        guard hasDirectory else {
            return false
        }

        let hasBattery = await checkRootOwnedNonSymlink(at: installedBatteryURL)
        guard hasBattery else {
            return false
        }

        return await checkRootOwnedNonSymlink(at: installedSmcURL)
    }

    private func checkRootOwnedNonSymlink(at url: URL) async -> Bool {
        do {
            _ = try await shell.run("/usr/bin/test", arguments: ["!", "-L", url.path])
            let result = try await shell.run("/usr/bin/stat", arguments: ["-f", "%u", url.path])
            return result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "0"
        } catch {
            return false
        }
    }
}
