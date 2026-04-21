import Foundation
import IOKit.ps

enum PowerSourceState {
    static func currentKind() -> PowerSourceKind {
        let snapshot = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let powerSource = IOPSGetProvidingPowerSourceType(snapshot).takeUnretainedValue() as String

        switch powerSource {
        case kIOPSACPowerValue:
            return .ac
        case kIOPSBatteryPowerValue:
            return .battery
        default:
            return .unknown
        }
    }

    static var isOnBatteryPower: Bool {
        currentKind() == .battery
    }
}

@MainActor
final class PowerSourceMonitor {
    private var runLoopSource: CFRunLoopSource?
    private let onChange: @MainActor () -> Void

    init(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
    }

    func start() {
        guard runLoopSource == nil else {
            return
        }

        let unmanagedSelf = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOPowerSourceCallbackType = { context in
            guard let context else {
                return
            }

            let monitor = Unmanaged<PowerSourceMonitor>.fromOpaque(context).takeUnretainedValue()
            Task { @MainActor in
                monitor.onChange()
            }
        }

        guard let source = IOPSNotificationCreateRunLoopSource(callback, unmanagedSelf)?.takeRetainedValue() else {
            return
        }

        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
    }

    func stop() {
        guard let runLoopSource else {
            return
        }

        CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .defaultMode)
        self.runLoopSource = nil
    }
}
