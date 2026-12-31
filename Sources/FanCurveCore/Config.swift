import Foundation

public enum ConfigError: Error, CustomStringConvertible {
    case message(String)

    public var description: String {
        switch self {
        case .message(let m): return m
        }
    }
}

public struct CurvePoint: Codable, Equatable, Sendable {
    public var tempC: Double
    public var rpm: Double

    public init(tempC: Double, rpm: Double) {
        self.tempC = tempC
        self.rpm = rpm
    }

    enum CodingKeys: String, CodingKey {
        case tempC = "temp_c"
        case rpm
    }
}

public enum AggregationMode: String, Codable, Sendable {
    case max
    case average
}

public struct SensorGroup: Codable, Equatable, Sendable {
    public var name: String
    public var keys: [String]
    public var mode: AggregationMode

    public init(name: String, keys: [String], mode: AggregationMode) {
        self.name = name
        self.keys = keys
        self.mode = mode
    }
}

public enum FusionMode: String, Codable, Sendable {
    case max
    case average
}

public struct FanCurveConfig: Codable, Equatable, Sendable {
    public var loopIntervalSeconds: Double
    public var fanIndex: Int
    public var groups: [SensorGroup]
    public var fusion: FusionMode
    public var curve: [CurvePoint]
    public var hysteresisCelsius: Double
    public var rpmDeadband: Double
    public var emaAlpha: Double
    public var fastAttackDeltaCelsius: Double
    public var maxRampUpRPMps: Double
    public var maxRampDownRPMps: Double
    public var minDwellSeconds: Double
    public var emergencyTempCelsius: Double
    public var staleTimeoutSeconds: Double
    public var minRPM: Double?
    public var maxRPM: Double?

    public init(
        loopIntervalSeconds: Double = 2.0,
        fanIndex: Int = 0,
        groups: [SensorGroup],
        fusion: FusionMode = .max,
        curve: [CurvePoint],
        hysteresisCelsius: Double = 2.5,
        rpmDeadband: Double = 50,
        emaAlpha: Double = 0.35,
        fastAttackDeltaCelsius: Double = 3.0,
        maxRampUpRPMps: Double = 400,
        maxRampDownRPMps: Double = 150,
        minDwellSeconds: Double = 3.0,
        emergencyTempCelsius: Double = 100.0,
        staleTimeoutSeconds: Double = 10.0,
        minRPM: Double? = nil,
        maxRPM: Double? = nil
    ) {
        self.loopIntervalSeconds = loopIntervalSeconds
        self.fanIndex = fanIndex
        self.groups = groups
        self.fusion = fusion
        self.curve = curve
        self.hysteresisCelsius = hysteresisCelsius
        self.rpmDeadband = rpmDeadband
        self.emaAlpha = emaAlpha
        self.fastAttackDeltaCelsius = fastAttackDeltaCelsius
        self.maxRampUpRPMps = maxRampUpRPMps
        self.maxRampDownRPMps = maxRampDownRPMps
        self.minDwellSeconds = minDwellSeconds
        self.emergencyTempCelsius = emergencyTempCelsius
        self.staleTimeoutSeconds = staleTimeoutSeconds
        self.minRPM = minRPM
        self.maxRPM = maxRPM
    }

    enum CodingKeys: String, CodingKey {
        case loopIntervalSeconds = "loop_interval_seconds"
        case fanIndex = "fan_index"
        case groups
        case fusion
        case curve
        case hysteresisCelsius = "hysteresis_celsius"
        case rpmDeadband = "rpm_deadband"
        case emaAlpha = "ema_alpha"
        case fastAttackDeltaCelsius = "fast_attack_delta_celsius"
        case maxRampUpRPMps = "max_ramp_up_rpm_per_sec"
        case maxRampDownRPMps = "max_ramp_down_rpm_per_sec"
        case minDwellSeconds = "min_dwell_seconds"
        case emergencyTempCelsius = "emergency_temp_celsius"
        case staleTimeoutSeconds = "stale_timeout_seconds"
        case minRPM = "min_rpm"
        case maxRPM = "max_rpm"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            loopIntervalSeconds: try c.decodeIfPresent(Double.self, forKey: .loopIntervalSeconds) ?? 2.0,
            fanIndex: try c.decodeIfPresent(Int.self, forKey: .fanIndex) ?? 0,
            groups: try c.decodeIfPresent([SensorGroup].self, forKey: .groups) ?? [],
            fusion: try c.decodeIfPresent(FusionMode.self, forKey: .fusion) ?? .max,
            curve: try c.decodeIfPresent([CurvePoint].self, forKey: .curve) ?? [],
            hysteresisCelsius: try c.decodeIfPresent(Double.self, forKey: .hysteresisCelsius) ?? 2.5,
            rpmDeadband: try c.decodeIfPresent(Double.self, forKey: .rpmDeadband) ?? 50,
            emaAlpha: try c.decodeIfPresent(Double.self, forKey: .emaAlpha) ?? 0.35,
            fastAttackDeltaCelsius: try c.decodeIfPresent(Double.self, forKey: .fastAttackDeltaCelsius) ?? 3.0,
            maxRampUpRPMps: try c.decodeIfPresent(Double.self, forKey: .maxRampUpRPMps) ?? 400,
            maxRampDownRPMps: try c.decodeIfPresent(Double.self, forKey: .maxRampDownRPMps) ?? 150,
            minDwellSeconds: try c.decodeIfPresent(Double.self, forKey: .minDwellSeconds) ?? 3.0,
            emergencyTempCelsius: try c.decodeIfPresent(Double.self, forKey: .emergencyTempCelsius) ?? 100.0,
            staleTimeoutSeconds: try c.decodeIfPresent(Double.self, forKey: .staleTimeoutSeconds) ?? 10.0,
            minRPM: try c.decodeIfPresent(Double.self, forKey: .minRPM),
            maxRPM: try c.decodeIfPresent(Double.self, forKey: .maxRPM)
        )
    }

    public func validated() throws -> FanCurveConfig {
        let fields: [String: Double] = [
            "loop_interval_seconds": loopIntervalSeconds, "hysteresis_celsius": hysteresisCelsius,
            "rpm_deadband": rpmDeadband, "ema_alpha": emaAlpha,
            "fast_attack_delta_celsius": fastAttackDeltaCelsius,
            "max_ramp_up_rpm_per_sec": maxRampUpRPMps, "max_ramp_down_rpm_per_sec": maxRampDownRPMps,
            "min_dwell_seconds": minDwellSeconds, "emergency_temp_celsius": emergencyTempCelsius,
            "stale_timeout_seconds": staleTimeoutSeconds,
        ]
        for (name, value) in fields where !value.isFinite {
            throw ConfigError.message("\(name) must be finite")
        }
        if let minRPM, !minRPM.isFinite { throw ConfigError.message("min_rpm must be finite") }
        if let maxRPM, !maxRPM.isFinite { throw ConfigError.message("max_rpm must be finite") }
        if loopIntervalSeconds < 0.2 || loopIntervalSeconds > 60 {
            throw ConfigError.message("loop_interval_seconds must be in 0.2...60")
        }
        if fanIndex < 0 || fanIndex > 7 {
            throw ConfigError.message("fan_index must be in 0...7")
        }
        if groups.isEmpty {
            throw ConfigError.message("groups must not be empty")
        }
        for group in groups {
            if group.keys.isEmpty {
                throw ConfigError.message("sensor group '\(group.name)' has no keys")
            }
        }
        if curve.count < 2 {
            throw ConfigError.message("curve needs at least two points")
        }
        for (i, point) in curve.enumerated() {
            if !point.tempC.isFinite || !point.rpm.isFinite {
                throw ConfigError.message("curve[\(i)] must be finite")
            }
            if point.tempC < -20 || point.tempC > 150 {
                throw ConfigError.message("curve[\(i)].temp_c out of range")
            }
            if point.rpm < 0 || point.rpm > 20000 {
                throw ConfigError.message("curve[\(i)].rpm out of range")
            }
            if i > 0 && point.tempC <= curve[i - 1].tempC {
                throw ConfigError.message("curve temperatures must be strictly increasing")
            }
        }
        if hysteresisCelsius < 0 || hysteresisCelsius > 20 {
            throw ConfigError.message("hysteresis_celsius must be in 0...20")
        }
        if rpmDeadband < 0 || rpmDeadband > 1000 {
            throw ConfigError.message("rpm_deadband must be in 0...1000")
        }
        if emaAlpha <= 0 || emaAlpha > 1 {
            throw ConfigError.message("ema_alpha must be in (0, 1]")
        }
        if fastAttackDeltaCelsius < 0 || fastAttackDeltaCelsius > 30 {
            throw ConfigError.message("fast_attack_delta_celsius must be in 0...30")
        }
        if maxRampUpRPMps <= 0 || maxRampDownRPMps <= 0 {
            throw ConfigError.message("ramp limits must be positive")
        }
        if minDwellSeconds < 0 || minDwellSeconds > 300 {
            throw ConfigError.message("min_dwell_seconds must be in 0...300")
        }
        if emergencyTempCelsius < curve.last!.tempC {
            throw ConfigError.message("emergency_temp_celsius must be at or above the last curve temperature")
        }
        if staleTimeoutSeconds < 1 || staleTimeoutSeconds > 300 {
            throw ConfigError.message("stale_timeout_seconds must be in 1...300")
        }
        if let minRPM, let maxRPM, minRPM >= maxRPM {
            throw ConfigError.message("min_rpm must be lower than max_rpm")
        }
        return self
    }

    public static func load(from url: URL) throws -> FanCurveConfig {
        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode(FanCurveConfig.self, from: data).validated()
        } catch let error as ConfigError {
            throw error
        } catch {
            throw ConfigError.message("cannot decode \(url.path): \(error)")
        }
    }

}
