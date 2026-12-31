import Foundation

/// Returns usable temperatures for one sensor group.
/// Apple Silicon can report 2.3°C or 40.0°C for stopped Tp cores; those are
/// sentinels, not temperatures that should be averaged with active cores.
public func temperatureValues(group: SensorGroup, readings: [String: Double]) -> [Double] {
    var values: [Double] = []
    var fallback: [Double] = []
    for key in group.keys {
        guard let raw = readings[key], raw.isFinite, raw > -20, raw < 150 else { continue }
        fallback.append(raw)
        if key.hasPrefix("Tp") && (abs(raw - 2.3) < 0.05 || abs(raw - 40.0) < 0.05) {
            continue
        }
        values.append(raw)
    }
    // If every Tp core is stopped, retain 40.0°C as a safe fallback, but never
    // turn an all-2.3°C sample into the displayed CPU temperature.
    if values.isEmpty {
        values = fallback.filter { abs($0 - 2.3) >= 0.05 }
    }
    if values.count >= 3 {
        let sorted = values.sorted()
        let median = sorted[sorted.count / 2]
        values = values.filter { $0 >= median - 25 && $0 <= median + 40 }
    }
    return values
}
