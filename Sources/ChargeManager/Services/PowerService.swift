import ChargeCore
import CoreFoundation
import Foundation
import IOKit.ps

@MainActor
final class PowerService {
    private var observation: PowerSourceObservation?

    func snapshot() -> BatterySnapshot {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else {
            return .unavailable
        }

        for source in sources {
            guard let details = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  details[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  details[kIOPSIsPresentKey] as? Bool != false
            else {
                continue
            }

            let powerSource: BatteryPowerSource
            switch details[kIOPSPowerSourceStateKey] as? String {
            case kIOPSACPowerValue: powerSource = .external
            case kIOPSBatteryPowerValue: powerSource = .battery
            default: powerSource = .unknown
            }

            let percentage: Int?
            if let current = details[kIOPSCurrentCapacityKey] as? Int,
               let maximum = details[kIOPSMaxCapacityKey] as? Int,
               current >= 0,
               maximum > 0 {
                let ratio = Double(min(current, maximum)) / Double(maximum)
                percentage = Int((ratio * 100).rounded())
            } else {
                percentage = nil
            }

            return BatterySnapshot(
                percentage: percentage,
                powerSource: powerSource,
                isCharging: details[kIOPSIsChargingKey] as? Bool ?? false
            )
        }

        return .unavailable
    }

    func startObserving(_ handler: @escaping @MainActor @Sendable () -> Void) {
        observation = PowerSourceObservation(handler: handler)
    }

    func stopObserving() {
        observation = nil
    }
}

private final class PowerSourceObservation {
    let handler: @MainActor @Sendable () -> Void
    private var source: CFRunLoopSource?

    @MainActor
    init(handler: @escaping @MainActor @Sendable () -> Void) {
        self.handler = handler

        source = IOPSNotificationCreateRunLoopSource(
            handlePowerSourceChange,
            Unmanaged.passUnretained(self).toOpaque()
        )?.takeRetainedValue()

        if let source {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
    }

    deinit {
        if let source {
            CFRunLoopSourceInvalidate(source)
        }
    }
}

private func handlePowerSourceChange(_ context: UnsafeMutableRawPointer?) {
    guard let context else { return }
    let observation = Unmanaged<PowerSourceObservation>.fromOpaque(context).takeUnretainedValue()
    let handler = observation.handler
    // The observation registers this source only on the main run loop.
    MainActor.assumeIsolated {
        handler()
    }
}
