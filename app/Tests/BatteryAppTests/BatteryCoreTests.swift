import XCTest
@testable import BatteryApp

final class BatteryStatusParserTests: XCTestCase {
    func testParsesChargingStatusCSV() throws {
        let status = try BatteryStatusParser.parse(csvLine: "82,3:21,enabled,,80\n")

        XCTAssertEqual(status.percentage, 82)
        XCTAssertEqual(status.remaining, "3:21")
        XCTAssertTrue(status.charging)
        XCTAssertFalse(status.discharging)
        XCTAssertEqual(status.maintainTarget, "80")
        XCTAssertEqual(status.batteryState, "82% (3:21 remaining)")
        XCTAssertEqual(status.daemonState, "smc charging enabled")
    }

    func testParsesForceDischargeStatusCSV() throws {
        let status = try BatteryStatusParser.parse(csvLine: "79,2:00,disabled,discharging,75")

        XCTAssertEqual(status.percentage, 79)
        XCTAssertEqual(status.remaining, "2:00")
        XCTAssertFalse(status.charging)
        XCTAssertTrue(status.discharging)
        XCTAssertEqual(status.maintainTarget, "75")
        XCTAssertEqual(status.daemonState, "forcing discharge to 75%")
    }

    func testNormalizesUnknownRemainingAndBlankMaintainTarget() throws {
        let status = try BatteryStatusParser.parse(csvLine: "63,n/a,disabled,, ")

        XCTAssertEqual(status.remaining, "unknown")
        XCTAssertNil(status.maintainTarget)
        XCTAssertEqual(status.daemonState, "smc charging disabled")
    }
}

final class RefreshIntervalPolicyTests: XCTestCase {
    func testUsesFastRefreshWhenFarFromLimitOnAdapterPower() {
        let status = BatteryStatus(
            percentage: 35,
            remaining: "5:42",
            charging: true,
            discharging: false,
            maintainTarget: "80"
        )

        XCTAssertEqual(
            RefreshIntervalPolicy.interval(for: status, onBatteryPower: false),
            30
        )
    }

    func testUsesSlowRefreshWhenCloseToMaintainTarget() {
        let status = BatteryStatus(
            percentage: 78,
            remaining: "4:10",
            charging: true,
            discharging: false,
            maintainTarget: "80"
        )

        XCTAssertEqual(
            RefreshIntervalPolicy.interval(for: status, onBatteryPower: false),
            600
        )
    }

    func testUsesSlowRefreshWhenRunningOnBatteryPower() {
        let status = BatteryStatus(
            percentage: 20,
            remaining: "1:55",
            charging: false,
            discharging: false,
            maintainTarget: "80"
        )

        XCTAssertEqual(
            RefreshIntervalPolicy.interval(for: status, onBatteryPower: true),
            600
        )
    }

    func testUsesSlowRefreshWhenBatteryIsFullAndCharging() {
        let status = BatteryStatus(
            percentage: 100,
            remaining: "charged",
            charging: true,
            discharging: false,
            maintainTarget: "80"
        )

        XCTAssertEqual(
            RefreshIntervalPolicy.interval(for: status, onBatteryPower: false),
            600
        )
    }
}

final class BatteryIconAssetNameTests: XCTestCase {
    func testFloorsPercentagesToTheNearestFive() {
        XCTAssertEqual(
            BatteryIconAssetName.make(percentage: 83, active: true),
            "battery-active-80-Template"
        )
        XCTAssertEqual(
            BatteryIconAssetName.make(percentage: 99, active: false),
            "battery-inactive-95-Template"
        )
    }
}

final class MaintenanceSettingParserTests: XCTestCase {
    func testParsesPercentageRangeWithForceDischarge() throws {
        let setting = try MaintenanceSettingParser.parse(
            percentageTrackerLine: "70-80 --force-discharge",
            voltageTrackerLine: nil
        )

        XCTAssertEqual(setting.menuLabelTarget, "70% - 80%")
        XCTAssertEqual(setting.commandArguments(forceDischargeAllowed: true), ["70-80", "--force-discharge"])
        XCTAssertEqual(setting.commandArguments(forceDischargeAllowed: false), ["70-80"])
    }

    func testParsesVoltageSetting() throws {
        let setting = try MaintenanceSettingParser.parse(
            percentageTrackerLine: nil,
            voltageTrackerLine: "11.4 0.3"
        )

        XCTAssertEqual(setting.menuLabelTarget, "11.4V ±0.3V")
        XCTAssertEqual(setting.commandArguments(forceDischargeAllowed: false), ["11.4V", "0.3V"])
    }

    func testCurrentAppPreferenceCanEnableForceDischargeForPlainPercentageTargets() throws {
        let setting = try MaintenanceSettingParser.parse(
            percentageTrackerLine: "80",
            voltageTrackerLine: nil
        )

        XCTAssertEqual(setting.commandArguments(forceDischargeAllowed: true), ["80", "--force-discharge"])
    }
}

final class MaintenanceSettingUserInputParserTests: XCTestCase {
    func testParsesCustomSinglePercentageInput() throws {
        let setting = try MaintenanceSettingUserInputParser.parse("80")

        XCTAssertEqual(setting.menuLabelTarget, "80%")
        XCTAssertEqual(setting.commandArguments(forceDischargeAllowed: false), ["80"])
    }

    func testParsesCustomRangeInput() throws {
        let setting = try MaintenanceSettingUserInputParser.parse("72-78")

        XCTAssertEqual(setting.menuLabelTarget, "72% - 78%")
        XCTAssertEqual(setting.commandArguments(forceDischargeAllowed: false), ["72-78"])
    }

    func testParsesCustomVoltageInputWithPlusMinusNotation() throws {
        let setting = try MaintenanceSettingUserInputParser.parse("11.4V ±0.3V")

        XCTAssertEqual(setting.menuLabelTarget, "11.4V ±0.3V")
        XCTAssertEqual(setting.commandArguments(forceDischargeAllowed: false), ["11.4V", "0.3V"])
    }
}

final class LimiterPresentationTests: XCTestCase {
    func testBuildsPauseTitleForActiveSetting() {
        let title = LimiterPresentation.primaryActionTitle(
            savedSetting: MaintenanceSetting(kind: .percentage(setting: "70-80", trackerWantsForceDischarge: false)),
            limiterEnabled: true
        )

        XCTAssertEqual(title, "Pause 70% - 80% limit")
    }

    func testBuildsResumeTitleForPausedSetting() {
        let title = LimiterPresentation.primaryActionTitle(
            savedSetting: MaintenanceSetting(kind: .percentage(setting: "70-80", trackerWantsForceDischarge: false)),
            limiterEnabled: false
        )

        XCTAssertEqual(title, "Resume 70% - 80% limit")
    }

    func testBuildsStartTitleWhenNoSavedSettingExists() {
        let title = LimiterPresentation.primaryActionTitle(
            savedSetting: nil,
            limiterEnabled: false
        )

        XCTAssertEqual(title, "Start 80% battery limit")
    }
}

final class PowerSourceReactionPolicyTests: XCTestCase {
    func testReappliesLimiterWhenPowerSourceChangesWhileActive() {
        XCTAssertTrue(
            PowerSourceReactionPolicy.shouldReapplyLimiter(
                previous: .ac,
                current: .battery,
                limiterEnabled: true
            )
        )
    }

    func testDoesNotReapplyLimiterWhenPaused() {
        XCTAssertFalse(
            PowerSourceReactionPolicy.shouldReapplyLimiter(
                previous: .ac,
                current: .battery,
                limiterEnabled: false
            )
        )
    }

    func testDoesNotReapplyLimiterWhenPowerSourceHasNotChanged() {
        XCTAssertFalse(
            PowerSourceReactionPolicy.shouldReapplyLimiter(
                previous: .ac,
                current: .ac,
                limiterEnabled: true
            )
        )
    }
}
