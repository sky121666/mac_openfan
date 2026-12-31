import Foundation

public enum ControlAction: String, Sendable {
    case curveUp = "curve_up"
    case curveDown = "curve_down"
    case hold
    case emergency
    case fallbackAuto = "fallback_auto"
    case waitingForSensors = "waiting_for_sensors"
}

public struct ControlDecision: Sendable {
    public var targetRPM: Double?
    public var controlTempC: Double?
    public var smoothedTempC: Double?
    public var maxSensorTempC: Double?
    public var groupTempsC: [String: Double]
    public var action: ControlAction
    public var reason: String

    public init(targetRPM: Double?, controlTempC: Double?, smoothedTempC: Double?,
                maxSensorTempC: Double?, groupTempsC: [String: Double],
                action: ControlAction, reason: String) {
        self.targetRPM = targetRPM
        self.controlTempC = controlTempC
        self.smoothedTempC = smoothedTempC
        self.maxSensorTempC = maxSensorTempC
        self.groupTempsC = groupTempsC
        self.action = action
        self.reason = reason
    }
}

/// Stateful curve controller. Deterministic and independent from SMC, so it can
/// be unit-tested without touching hardware.
public final class FanCurveController {
    private let config: FanCurveConfig
    private let curve: FanCurve

    private var smoothedTempC: Double?
    private var lastTargetRPM: Double?
    private var lastUpdateTime: TimeInterval = 0
    private var lastChangeTime: TimeInterval = -.infinity
    private var lastValidSensorTime: TimeInterval = -.infinity

    public init(config: FanCurveConfig) {
        self.config = config
        self.curve = FanCurve(points: config.curve)
    }

    public func update(readings: [String: Double],
                       fanMin: Double,
                       fanMax: Double,
                       actualRPM: Double,
                       now: TimeInterval) -> ControlDecision {
        let effectiveMin = config.minRPM ?? fanMin
        let effectiveMax = config.maxRPM ?? fanMax
        let hardMin = min(effectiveMin, effectiveMax)
        let hardMax = max(effectiveMin, effectiveMax)

        if lastTargetRPM == nil {
            lastTargetRPM = min(max(actualRPM.isFinite ? actualRPM : hardMin, hardMin), hardMax)
        }

        var bestGroup: [String: Double] = [:]
        var allValues: [Double] = []

        for group in config.groups {
            var values: [Double] = []
            for key in group.keys {
                if let raw = readings[key], raw.isFinite, raw > -20, raw < 150 {
                    values.append(raw)
                }
            }
            guard !values.isEmpty else { continue }
            // Drop impossible outliers such as a disconnected sensor reading 2.4C
            // in a group whose other members are around 60C.
            if values.count >= 3 {
                let sorted = values.sorted()
                let median = sorted[sorted.count / 2]
                values = values.filter { $0 >= median - 25 && $0 <= median + 40 }
            }
            allValues.append(contentsOf: values)
            switch group.mode {
            case .max:
                bestGroup[group.name] = values.max()!
            case .average:
                bestGroup[group.name] = values.reduce(0, +) / Double(values.count)
            }
        }

        guard !bestGroup.isEmpty else {
            let stale = lastValidSensorTime > -.infinity
                && now - lastValidSensorTime > config.staleTimeoutSeconds
            let action: ControlAction = stale ? .fallbackAuto : .waitingForSensors
            return ControlDecision(
                targetRPM: stale ? nil : lastTargetRPM,
                controlTempC: nil,
                smoothedTempC: smoothedTempC,
                maxSensorTempC: nil,
                groupTempsC: bestGroup,
                action: action,
                reason: stale
                    ? "no valid temperature sensors for \(String(format: "%.1f", now - lastValidSensorTime))s"
                    : "waiting for first valid temperature sample"
            )
        }

        lastValidSensorTime = now

        let controlTemp: Double
        switch config.fusion {
        case .max:
            controlTemp = bestGroup.values.max()!
        case .average:
            controlTemp = bestGroup.values.reduce(0, +) / Double(bestGroup.count)
        }
        let maxSensorTemp = allValues.max()!

        let smoothed: Double
        if let previous = smoothedTempC {
            if controlTemp > previous + config.fastAttackDeltaCelsius {
                smoothed = controlTemp
            } else {
                smoothed = previous + config.emaAlpha * (controlTemp - previous)
            }
        } else {
            smoothed = controlTemp
        }
        smoothedTempC = smoothed

        let elapsed = lastUpdateTime > 0
            ? max(0, now - lastUpdateTime)
            : config.loopIntervalSeconds
        lastUpdateTime = now

        // Emergency: bypass hysteresis, dwell and rate limits.
        if maxSensorTemp >= config.emergencyTempCelsius {
            lastTargetRPM = hardMax
            lastChangeTime = now
            return ControlDecision(
                targetRPM: hardMax,
                controlTempC: controlTemp,
                smoothedTempC: smoothed,
                maxSensorTempC: maxSensorTemp,
                groupTempsC: bestGroup,
                action: .emergency,
                reason: "emergency: \(String(format: "%.1f", maxSensorTemp))C >= \(String(format: "%.1f", config.emergencyTempCelsius))C"
            )
        }

        let upTarget = curve.rpm(for: smoothed)
        let downTarget = curve.rpm(for: smoothed - config.hysteresisCelsius)
        let previousTarget = lastTargetRPM!

        let desired: Double
        let action: ControlAction
        if upTarget > previousTarget + config.rpmDeadband {
            desired = upTarget
            action = .curveUp
        } else if downTarget < previousTarget - config.rpmDeadband {
            desired = downTarget
            action = .curveDown
        } else {
            desired = previousTarget
            action = .hold
        }

        if action != .hold && now - lastChangeTime < config.minDwellSeconds {
            return ControlDecision(
                targetRPM: previousTarget,
                controlTempC: controlTemp,
                smoothedTempC: smoothed,
                maxSensorTempC: maxSensorTemp,
                groupTempsC: bestGroup,
                action: .hold,
                reason: "minimum dwell time not reached"
            )
        }

        var limited = desired
        if desired > previousTarget {
            limited = min(desired, previousTarget + config.maxRampUpRPMps * elapsed)
        } else if desired < previousTarget {
            limited = max(desired, previousTarget - config.maxRampDownRPMps * elapsed)
        }
        limited = min(max(limited, hardMin), hardMax)

        if abs(limited - previousTarget) < 1.0 {
            return ControlDecision(
                targetRPM: previousTarget,
                controlTempC: controlTemp,
                smoothedTempC: smoothed,
                maxSensorTempC: maxSensorTemp,
                groupTempsC: bestGroup,
                action: .hold,
                reason: "within 1 RPM of previous target"
            )
        }

        lastChangeTime = now
        lastTargetRPM = limited
        return ControlDecision(
            targetRPM: limited,
            controlTempC: controlTemp,
            smoothedTempC: smoothed,
            maxSensorTempC: maxSensorTemp,
            groupTempsC: bestGroup,
            action: action,
            reason: "curve target \(String(format: "%.0f", desired)) RPM, rate-limited to \(String(format: "%.0f", limited))"
        )
    }

}
