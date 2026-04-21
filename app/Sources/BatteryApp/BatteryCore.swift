import Foundation

struct BatteryStatus: Equatable {
    let percentage: Int
    let remaining: String
    let charging: Bool
    let discharging: Bool
    let maintainTarget: String?

    var batteryState: String {
        "\(percentage)% (\(remaining) remaining)"
    }

    var daemonState: String {
        if discharging {
            return "forcing discharge to \(formattedDischargeTarget)"
        }

        return "smc charging \(charging ? "enabled" : "disabled")"
    }

    var refreshReferencePercentage: Int? {
        maintainTarget.flatMap(MaintenanceSetting.extractReferencePercentage(from:))
    }

    private var formattedDischargeTarget: String {
        guard let maintainTarget, !maintainTarget.isEmpty else {
            return "80%"
        }

        if maintainTarget.contains("%") || maintainTarget.contains("V") {
            return maintainTarget
        }

        return "\(maintainTarget)%"
    }
}

enum PowerSourceKind: Equatable {
    case ac
    case battery
    case unknown

    var displayName: String {
        switch self {
        case .ac:
            return "AC Power"
        case .battery:
            return "Battery Power"
        case .unknown:
            return "Unknown Power Source"
        }
    }
}

enum BatteryStatusParserError: Error {
    case invalidFormat(String)
}

enum BatteryStatusParser {
    static func parse(csvLine: String) throws -> BatteryStatus {
        let parts = csvLine
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: ",", omittingEmptySubsequences: false)
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }

        guard parts.count >= 5, let percentage = Int(parts[0]) else {
            throw BatteryStatusParserError.invalidFormat(csvLine)
        }

        let remaining = parts[1].wholeMatch(of: /\d{1,2}:\d{1,2}/) != nil ? parts[1] : "unknown"
        let charging = parts[2] == "enabled"
        let discharging = parts[3].contains("discharging")
        let maintainTarget = parts[4].isEmpty ? nil : parts[4]

        return BatteryStatus(
            percentage: percentage,
            remaining: remaining,
            charging: charging,
            discharging: discharging,
            maintainTarget: maintainTarget
        )
    }
}

enum RefreshIntervalPolicy {
    static let fast: TimeInterval = 30
    static let slow: TimeInterval = 600

    static func interval(for status: BatteryStatus, onBatteryPower: Bool) -> TimeInterval {
        let referencePercentage = status.refreshReferencePercentage ?? 80
        let percentageDelta = abs(status.percentage - referencePercentage)
        let batteryFullAndCharging = status.charging && status.percentage == 100

        if percentageDelta < 5 || onBatteryPower || batteryFullAndCharging {
            return slow
        }

        return fast
    }
}

enum BatteryIconAssetName {
    static func make(percentage: Int, active: Bool) -> String {
        let clamped = max(0, min(100, percentage))
        let roundedDown = (clamped / 5) * 5
        let state = active ? "active" : "inactive"
        return "battery-\(state)-\(roundedDown)-Template"
    }
}

struct MaintenanceSetting: Equatable {
    enum Kind: Equatable {
        case percentage(setting: String, trackerWantsForceDischarge: Bool)
        case voltage(target: String, hysteresis: String)
    }

    let kind: Kind

    static let defaultPercentage = MaintenanceSetting(
        kind: .percentage(setting: "80", trackerWantsForceDischarge: false)
    )

    static func percentage(_ setting: String) -> MaintenanceSetting {
        MaintenanceSetting(kind: .percentage(setting: setting, trackerWantsForceDischarge: false))
    }

    static func voltage(target: String, hysteresis: String) -> MaintenanceSetting {
        MaintenanceSetting(kind: .voltage(target: target, hysteresis: hysteresis))
    }

    var menuLabelTarget: String {
        switch kind {
        case let .percentage(setting, _):
            return Self.percentageLabel(from: setting)
        case let .voltage(target, hysteresis):
            return "\(target)V ±\(hysteresis)V"
        }
    }

    var rawInputString: String {
        switch kind {
        case let .percentage(setting, _):
            return setting
        case let .voltage(target, hysteresis):
            return "\(target)V ±\(hysteresis)V"
        }
    }

    var selectionIdentifier: String {
        switch kind {
        case let .percentage(setting, _):
            return "percentage:\(setting)"
        case let .voltage(target, hysteresis):
            return "voltage:\(target):\(hysteresis)"
        }
    }

    func commandArguments(forceDischargeAllowed: Bool) -> [String] {
        switch kind {
        case let .percentage(setting, _):
            var arguments = [setting]
            if forceDischargeAllowed {
                arguments.append("--force-discharge")
            }
            return arguments
        case let .voltage(target, hysteresis):
            return ["\(target)V", "\(hysteresis)V"]
        }
    }

    static func percentageLabel(from setting: String) -> String {
        if setting.contains("-") {
            let parts = setting.split(separator: "-", maxSplits: 1).map(String.init)
            guard parts.count == 2 else {
                return setting
            }
            return "\(parts[0])% - \(parts[1])%"
        }

        if setting.contains("%") {
            return setting
        }

        return "\(setting)%"
    }

    static func extractReferencePercentage(from text: String) -> Int? {
        if text.contains("V") {
            return nil
        }

        let matches = text.matches(of: /\d+/).map { Int($0.output) }
        if text.contains("-") {
            return matches.compactMap { $0 }.last
        }
        return matches.compactMap { $0 }.first
    }
}

enum MaintenanceSettingUserInputParserError: LocalizedError {
    case invalidInput(String)

    var errorDescription: String? {
        switch self {
        case let .invalidInput(input):
            return """
            Invalid maintenance target: \(input)

            Use a percentage like 80, a range like 70-80, or a voltage target like 11.4V ±0.3V.
            """
        }
    }
}

enum MaintenanceSettingUserInputParser {
    static func parse(_ rawInput: String) throws -> MaintenanceSetting {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmed.wholeMatch(of: /^\d+$/) != nil {
            return .percentage(trimmed)
        }

        if let rangeMatch = trimmed.firstMatch(of: /^(\d+)\s*-\s*(\d+)$/) {
            let lower = String(rangeMatch.output.1)
            let upper = String(rangeMatch.output.2)
            return .percentage("\(lower)-\(upper)")
        }

        if let voltagePair = parseVoltagePair(from: trimmed) {
            return .voltage(target: voltagePair.target, hysteresis: voltagePair.hysteresis)
        }

        throw MaintenanceSettingUserInputParserError.invalidInput(rawInput)
    }

    private static func parseVoltagePair(from input: String) -> (target: String, hysteresis: String)? {
        let normalized = input
            .replacingOccurrences(of: "±", with: " ")
            .replacingOccurrences(of: ",", with: ".")
        let pattern = /^([0-9]+(?:\.[0-9]+)?)\s*V?\s+([0-9]+(?:\.[0-9]+)?)\s*V?$/

        if let match = normalized.firstMatch(of: pattern) {
            return (String(match.output.1), String(match.output.2))
        }

        let singlePattern = /^([0-9]+(?:\.[0-9]+)?)\s*V?$/
        if let match = normalized.firstMatch(of: singlePattern) {
            return (String(match.output.1), "0.1")
        }

        return nil
    }
}

enum LimiterPresentation {
    static func primaryActionTitle(savedSetting: MaintenanceSetting?, limiterEnabled: Bool) -> String {
        let label = (savedSetting ?? .defaultPercentage).menuLabelTarget

        if limiterEnabled {
            return "Pause \(label) limit"
        }

        if savedSetting != nil {
            return "Resume \(label) limit"
        }

        return "Start \(label) battery limit"
    }

    static func stateDescription(savedSetting: MaintenanceSetting?, limiterEnabled: Bool) -> String {
        guard let savedSetting else {
            return "No maintenance target configured"
        }

        if limiterEnabled {
            return "Maintaining \(savedSetting.menuLabelTarget)"
        }

        return "Paused at \(savedSetting.menuLabelTarget)"
    }
}

enum PowerSourceReactionPolicy {
    static func shouldReapplyLimiter(
        previous: PowerSourceKind?,
        current: PowerSourceKind,
        limiterEnabled: Bool
    ) -> Bool {
        guard limiterEnabled, let previous else {
            return false
        }

        return previous != current
    }
}

enum MaintenanceSettingParserError: Error {
    case missingSetting
    case invalidVoltage(String)
}

enum MaintenanceSettingParser {
    static func parse(
        percentageTrackerLine: String?,
        voltageTrackerLine: String?
    ) throws -> MaintenanceSetting {
        if let percentageTrackerLine = cleanedLine(percentageTrackerLine) {
            let fields = percentageTrackerLine.split(whereSeparator: \.isWhitespace).map(String.init)
            guard let setting = fields.first else {
                throw MaintenanceSettingParserError.missingSetting
            }
            let wantsForceDischarge = fields.dropFirst().contains("--force-discharge")
            return MaintenanceSetting(
                kind: .percentage(
                    setting: setting,
                    trackerWantsForceDischarge: wantsForceDischarge
                )
            )
        }

        if let voltageTrackerLine = cleanedLine(voltageTrackerLine) {
            let fields = voltageTrackerLine.split(whereSeparator: \.isWhitespace).map(String.init)
            guard fields.count >= 2 else {
                throw MaintenanceSettingParserError.invalidVoltage(voltageTrackerLine)
            }
            return MaintenanceSetting(kind: .voltage(target: fields[0], hysteresis: fields[1]))
        }

        throw MaintenanceSettingParserError.missingSetting
    }

    private static func cleanedLine(_ line: String?) -> String? {
        guard let line = line?.trimmingCharacters(in: .whitespacesAndNewlines), !line.isEmpty else {
            return nil
        }
        return line
    }
}
